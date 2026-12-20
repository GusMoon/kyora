/// **Inicio** («Todo»): lo que suena, lo último del chat, los recordatorios y los archivos e imágenes recientes.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../KYORA/util/format.dart';
import '../data/phone_library.dart';
import '../state/hera_state.dart';
import '../state/reminders.dart';
import '../theme/widgets.dart';
import 'actions.dart';
import 'common.dart';
import 'reminder_editor.dart';
import 'shell.dart';
import 'song.dart';

class HomeTab extends StatefulWidget {
  const HomeTab({super.key});

  @override
  State<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<HomeTab> {
  bool _images = true;

  @override
  Widget build(BuildContext context) {
    final state = HeraScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([state.player, state.chat, state.reminders, state.library, state.local]),
      builder: (context, _) => ListView(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        children: [
          const HeraSection('Sonando ahora', trailing: HeraTag('MP3 local', wine: true)),
          const _NowPlaying(),
          ..._chat(context, state),
          ..._reminders(context, state),
          ..._recent(context, state),
        ],
      ),
    );
  }

  List<Widget> _chat(BuildContext context, HeraState state) {
    final chat = state.chat;
    final last = chat.messages.lastOrNull;
    return [
      HeraSection('Notificaciones recientes', badge: chat.unread, trailing: HeraLink('Chats', onTap: () => heraGoTab(context, HeraTab.chat))),
      HeraList(
        children: [
          HeraRow(
            key: const Key('home-chat'),
            leading: const HeraAvatar(name: 'Administrador', size: 40),
            title: 'Administrador',
            subtitle: last == null ? 'Escríbele cuando quieras' : '${chat.isMine(last) ? 'Tú: ' : ''}${last.preview}',
            trailing: last == null
                ? null
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(whenText(last.createdAt), style: hMono(11, color: Hc.ink)),
                      if (chat.unread > 0) ...[const SizedBox(height: 4), HeraBadge(chat.unread)],
                    ],
                  ),
            onTap: () => heraGoTab(context, HeraTab.chat),
          ),
        ],
      ),
    ];
  }

  List<Widget> _reminders(BuildContext context, HeraState state) {
    final reminders = state.reminders;
    final shown = reminders.items.take(4).toList();
    return [
      HeraSection(
        'Recordatorios',
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (reminders.pending > 0) Text('${reminders.pending} pendientes', style: hBody(12, color: Hc.wine, weight: 700)),
            const SizedBox(width: 8),
            HeraButton(key: const Key('reminder-new'), label: 'Nuevo', icon: Icons.add_rounded, small: true, soft: true, onTap: () => editReminder(context)),
          ],
        ),
      ),
      if (shown.isEmpty)
        HeraCard(sand: true, child: Text('No tienes recordatorios. Toca «Nuevo» para crear uno.', style: hBody(13, color: Hc.muted)))
      else
        HeraList(sand: true, children: [for (final r in shown) _ReminderRow(r)]),
    ];
  }

  List<Widget> _recent(BuildContext context, HeraState state) {
    final library = state.library;
    final list = (_images ? library.images : library.files).take(3).toList();
    return [
      HeraSection(
        'Archivos e imágenes recientes',
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            HeraChip(label: 'Imágenes', selected: _images, onTap: () => setState(() => _images = true)),
            const SizedBox(width: 6),
            HeraChip(label: 'Archivos', selected: !_images, onTap: () => setState(() => _images = false)),
          ],
        ),
      ),
      if (library.access == false)
        HeraEmpty(
          icon: Icons.folder_off_rounded,
          text: 'HERA necesita permiso para ver tus archivos e imágenes.',
          action: 'Dar acceso',
          onAction: () => unawaited(library.askAccess()),
        )
      else if (list.isEmpty)
        HeraCard(child: Text(library.loading ? 'Buscando…' : 'Todavía no hay nada aquí.', style: hBody(13, color: Hc.muted)))
      else
        HeraList(
          children: [
            for (final file in list)
              HeraRow(
                leading: file.kind == FileKind.image ? PhoneThumb(file.path) : fileIconBox(file.kind),
                title: file.name,
                subtitle: '${shortPath(file.folderPath)} · ${shortDay(file.modified)}',
                trailing: Text(humanSize(file.size), style: hMono(11, color: Hc.ink)),
                onTap: () => openFile(context, file, among: file.kind == FileKind.image ? library.images : null),
                onLongPress: () => showFileActions(context, file),
              ),
          ],
        ),
    ];
  }
}

class _NowPlaying extends StatelessWidget {
  const _NowPlaying();

  @override
  Widget build(BuildContext context) {
    final state = HeraScope.of(context);
    final player = state.player;
    final track = player.current;
    if (track == null) {
      return HeraCard(
        sand: true,
        child: Row(
          children: [
            const SongArt(null, size: 56),
            const SizedBox(width: 12),
            Expanded(child: Text('Nada sonando', style: hBody(14, weight: 700))),
            HeraRoundButton(
              key: const Key('home-shuffle'),
              icon: Icons.play_arrow_rounded,
              filled: true,
              size: 44,
              tooltip: 'Poner música',
              onTap: () async {
                final songs = await state.local.allTracks();
                if (songs.isEmpty) {
                  if (context.mounted) heraGoTab(context, HeraTab.music);
                  return;
                }
                await player.playShuffled(songs);
              },
            ),
          ],
        ),
      );
    }
    final parts = songParts(track);
    return HeraCard(
      sand: true,
      onTap: () => heraGoTab(context, HeraTab.music),
      child: Column(
        children: [
          Row(
            children: [
              SongArt(track, size: 56),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '● ${player.playing ? 'Sonando' : 'En pausa'} · ${track.isLocal ? songFolder(state, track) : 'Servidor'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: hBody(11, color: Hc.wine, weight: 700),
                    ),
                    Text(parts.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: hTitle(15)),
                    if (parts.artist != null) Text(parts.artist!, maxLines: 1, overflow: TextOverflow.ellipsis, style: hBody(12, color: Hc.muted)),
                  ],
                ),
              ),
              HeraRoundButton(icon: player.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, filled: true, size: 40, tooltip: player.playing ? 'Pausa' : 'Seguir', onTap: player.toggle),
              const SizedBox(width: 6),
              HeraRoundButton(icon: Icons.skip_next_rounded, size: 36, tooltip: 'Siguiente', onTap: player.next),
            ],
          ),
          SongProgress(player: player),
        ],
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
    final when = at == null ? '' : (sameDay(at, DateTime.now()) ? hourText(at) : '${shortDay(at)} ${hourText(at)}');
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
              : const HeraIconBox(Icons.alarm_rounded, color: Hc.surface, size: 36),
        ),
      ),
      title: reminder.title,
      subtitle: reminder.note.isEmpty ? null : reminder.note,
      titleColor: reminder.done ? Hc.muted : null,
      trailing: Text(when, style: hMono(11, color: late ? Hc.danger : Hc.ink)),
      onTap: () => editReminder(context, reminder),
    );
  }
}
