/// **Inicio** («Todo»): lo que suena, el espacio y la tele, el clima, los mensajes y avisos, y los recordatorios.
library;

import 'package:flutter/material.dart';

import '../../kyora/data/tv/tvDevice.dart';
import '../../kyora/util/format.dart';
import '../app.dart' show HeraSession;
import '../state/heraState.dart';
import '../theme/widgets.dart';
import 'messages.dart';
import 'reminderEditor.dart';
import 'reminders.dart';
import 'shell.dart';
import 'song.dart';
import 'tv/tvRoom.dart';
import 'tv/tvWidgets.dart' show tvLabel, tvOriginal;
import 'weather.dart';

/// Cada panel escucha lo suyo: son `const` y no se redibujarían porque lo hiciera quien los pone.
class HomeTab extends StatelessWidget {
  const HomeTab({super.key});

  @override
  Widget build(BuildContext context) {
    final state = HeraScope.of(context);
    // todo de una vez (es poco): así cada bloque está siempre ahí al deslizar
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _GuestNotice(),
          const _NowPlaying(),
          const SizedBox(height: 10),
          const _Pair(_SpaceTile(), _TvTile()),
          if (state.weather != null) ...[const SizedBox(height: 10), const WeatherCard()],
          const SizedBox(height: 10),
          const _Pair(_MessagesTile(), _RemindersTile()),
        ],
      ),
    );
  }
}

/// Sin cuenta: lo que falta y cómo activarlo.
class _GuestNotice extends StatelessWidget {
  const _GuestNotice();

  @override
  Widget build(BuildContext context) {
    final state = HeraScope.of(context);
    return ListenableBuilder(
      listenable: state.settings,
      builder: (context, _) => !state.guest
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: HeraCard(
                key: const Key('home-guest'),
                radius: 22,
                onTap: HeraSession.of(context).signIn,
                child: Row(
                  children: [
                    const HeraIconBox.wine(Icons.lock_open_rounded, size: 36),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Estás sin cuenta', style: hBody(13, weight: 800)),
                          Text('Toca para entrar con tu correo y activar el chat y lo del servidor.', style: hBody(11, color: Hc.muted)),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, color: Hc.muted),
                  ],
                ),
              ),
            ),
    );
  }
}

/// Dos paneles en una fila, igual de altos.
class _Pair extends StatelessWidget {
  const _Pair(this.first, this.second);

  final Widget first;
  final Widget second;

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: first),
        const SizedBox(width: 10),
        Expanded(child: second),
      ],
    ),
  );
}

class _NowPlaying extends StatelessWidget {
  const _NowPlaying();

  @override
  Widget build(BuildContext context) {
    final state = HeraScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([state.player, state.local]),
      builder: (context, _) {
        final player = state.player;
        final track = player.current;
        final parts = track == null ? null : songParts(track);
        final where = track == null ? 'MP3 local' : (track.isLocal ? songFolder(state, track) : 'Servidor');
        return HeraCard(
          sand: true,
          radius: 22,
          onTap: () => heraGoTab(context, HeraTab.music),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  // el puntito de «en marcha»
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(color: Hc.wine, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${track != null && !player.playing ? 'En pausa' : 'Sonando ahora'} · $where',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: hBody(11, color: Hc.wine, weight: 700),
                    ),
                  ),
                  Text('Abrir →', style: hBody(11, weight: 700)),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  SongArt(track, size: 56),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(parts?.title ?? 'Nada sonando', maxLines: 1, overflow: TextOverflow.ellipsis, style: hTitle(16)),
                        Text(
                          parts?.artist ?? (track == null ? 'Toca el botón para poner tu música' : ''),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: hBody(12, color: Hc.muted),
                        ),
                      ],
                    ),
                  ),
                  if (track == null)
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
                    )
                  else ...[
                    HeraRoundButton(icon: player.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, filled: true, size: 44, tooltip: player.playing ? 'Pausa' : 'Seguir', onTap: player.toggle),
                    const SizedBox(width: 6),
                    HeraRoundButton(icon: Icons.skip_next_rounded, size: 38, tooltip: 'Siguiente', onTap: player.next),
                  ],
                ],
              ),
              if (track != null) SongProgress(player: player),
            ],
          ),
        );
      },
    );
  }
}

/// Cuánto ocupado tiene el teléfono.
class _SpaceTile extends StatelessWidget {
  const _SpaceTile();

  @override
  Widget build(BuildContext context) {
    final state = HeraScope.of(context);
    return ListenableBuilder(
      listenable: state.network,
      builder: (context, _) {
        final stats = HeraScope.of(context).network.stats;
        final total = stats?.storageTotal, free = stats?.storageFree;
        final used = total == null || free == null || total <= 0 ? null : ((total - free) / total).clamp(0.0, 1.0);
        return HeraCard(
          key: const Key('home-space'),
          radius: 22,
          onTap: () => heraGoTab(context, HeraTab.files),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(child: Text('Espacio', style: hBody(13, weight: 800))),
                  Icon(Icons.sd_storage_rounded, size: 16, color: Hc.muted),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: 82,
                height: 82,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CircularProgressIndicator(value: used ?? 0, strokeWidth: 9, strokeCap: StrokeCap.round, backgroundColor: Hc.sand),
                    Center(child: Text(used == null ? '–' : '${(used * 100).round()}%', style: hTitle(18))),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Text(
                free == null ? 'Calculando…' : '${humanSize(free)} libres',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: hBody(12, color: Hc.muted),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// La tele de casa: la preferida (con su estado) o, si no se eligió, la que haya.
class _TvTile extends StatelessWidget {
  const _TvTile();

  @override
  Widget build(BuildContext context) {
    final state = HeraScope.of(context);
    final directory = state.services.tvDirectory;
    return ListenableBuilder(
      listenable: Listenable.merge([state, state.settings, directory]),
      builder: (context, _) {
        final control = state.tv;
        final favorite = state.favoriteTv;
        final TvDevice? tv = favorite ?? control?.device ?? directory.devices.firstOrNull;
        return ListenableBuilder(
          listenable: control ?? directory,
          builder: (context, _) {
            // con el mando abierto de esa misma tele se sabe más
            final live = control != null && control.device.id == tv?.id && control.online;
            final found = tv != null && directory.isFound(tv.id);
            final volume = live ? control.snapshot.volume : null;
            final connected = favorite != null ? state.favoriteConnected : live;
            final detail = tv == null
                ? 'Toca para buscarla'
                : connected == true
                ? 'Conectada${volume == null ? '' : ' · Vol $volume'}'
                : favorite != null
                ? (connected == null ? 'Comprobando…' : 'No conectada')
                : (found ? 'En la red' : 'Toca para conectar');
            final original = tv == null ? null : tvOriginal(tv);
            return HeraCard(
              key: const Key('home-tv'),
              sand: true,
              radius: 22,
              onTap: () {
                if (tv != null) state.openTv(tv.id);
                heraGoTab(context, HeraTab.tv);
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      HeraIconBox.wine(favorite == null ? Icons.tv_rounded : Icons.star_rounded, size: 30),
                      const Spacer(),
                      Icon(Icons.arrow_outward_rounded, size: 18, color: Hc.ink),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TvRoom(on: connected == true || (favorite == null && found), height: 62, radius: 12),
                  const SizedBox(height: 8),
                  Text(tv == null ? 'Televisor' : tvLabel(tv), maxLines: 1, overflow: TextOverflow.ellipsis, style: hBody(13, weight: 800)),
                  if (original != null)
                    Text(
                      original,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: hBody(10, color: Hc.muted),
                    ),
                  Text(
                    detail,
                    key: const Key('home-tv-status'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: hBody(11, color: connected == true ? Hc.ok : Hc.muted, weight: connected == true ? 700 : 500),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

/// El título de un panel, con su número de pendientes.
class _PanelTitle extends StatelessWidget {
  const _PanelTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10, bottom: 8),
    child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: hBody(13, weight: 800)),
  );
}

/// Una línea de un panel: quién o qué, y debajo el detalle.
class _PanelLine extends StatelessWidget {
  const _PanelLine({super.key, required this.title, required this.detail});

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: hBody(12, weight: 700)),
        if (detail.isNotEmpty)
          Text(
            detail,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: hBody(11, color: Hc.muted),
          ),
      ],
    ),
  );
}

/// Lo que se lee en un panel vacío: toca para agregar (o activar).
class _PanelHint extends StatelessWidget {
  const _PanelHint(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Column(
      children: [
        Icon(icon, size: 28, color: Hc.wine),
        const SizedBox(height: 6),
        Text(
          text,
          textAlign: TextAlign.center,
          style: hBody(12, color: Hc.muted),
        ),
      ],
    ),
  );
}

/// Mensajes y notificaciones: lo último de los dos.
class _MessagesTile extends StatelessWidget {
  const _MessagesTile();

  @override
  Widget build(BuildContext context) {
    final state = HeraScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([state.messages, state.chat, state.settings]),
      builder: (context, _) {
        final chat = state.chat;
        final messages = state.messages;
        final last = chat.messages.lastOrNull;
        final latest = [
          if (last != null) (at: last.createdAt, line: _PanelLine(key: const Key('home-chat'), title: state.settings.adminName, detail: '${chat.isMine(last) ? 'Tú: ' : ''}${last.preview}')),
          for (final n in [...messages.items, ...messages.others]) (at: n.time, line: _PanelLine(title: n.title ?? n.app ?? 'Aviso', detail: n.text?.replaceAll('\n', ' ') ?? n.app ?? '')),
        ]..sort((a, b) => b.at.compareTo(a.at));
        final waiting = chat.unread + messages.items.length + messages.others.length;
        final off = messages.access == false;
        return HeraCard(
          key: const Key('home-messages'),
          radius: 22,
          onTap: () => heraPush<void>(context, const MessagesScreen(), name: 'messages'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [const HeraIconBox(Icons.notifications_rounded, size: 30), const Spacer(), if (waiting > 0) HeraBadge(waiting)]),
              const _PanelTitle('Mensajes y avisos'),
              for (final entry in latest.take(2)) entry.line,
              if (off)
                const _PanelHint(Icons.add_circle_outline_rounded, 'Toca para activar los del teléfono')
              else if (latest.isEmpty)
                const _PanelHint(Icons.mark_chat_read_rounded, 'No hay nada nuevo'),
            ],
          ),
        );
      },
    );
  }
}

/// Los pendientes más próximos; sin ninguno, invita a agregar.
class _RemindersTile extends StatelessWidget {
  const _RemindersTile();

  @override
  Widget build(BuildContext context) {
    final state = HeraScope.of(context);
    return ListenableBuilder(
      listenable: state.reminders,
      builder: (context, _) {
        final reminders = HeraScope.of(context).reminders;
        final pending = [
          for (final r in reminders.items)
            if (!r.done) r,
        ];
        return HeraCard(
          key: const Key('home-reminders'),
          sand: true,
          radius: 22,
          // sin nada que ver, tocar es agregar
          onTap: () => reminders.items.isEmpty ? editReminder(context) : heraPush<void>(context, const RemindersScreen(), name: 'reminders'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const HeraIconBox.wine(Icons.alarm_rounded, size: 30),
                  const Spacer(),
                  if (pending.isNotEmpty) HeraBadge(pending.length),
                  const SizedBox(width: 6),
                  HeraRoundButton(key: const Key('reminder-new'), icon: Icons.add_rounded, size: 30, tooltip: 'Nuevo recordatorio', onTap: () => editReminder(context)),
                ],
              ),
              const _PanelTitle('Recordatorios'),
              for (final r in pending.take(2)) _PanelLine(key: Key('home-reminder-${r.id}'), title: r.title, detail: reminderWhen(r)),
              if (pending.isEmpty) const _PanelHint(Icons.add_circle_outline_rounded, 'Toca para agregar un recordatorio'),
            ],
          ),
        );
      },
    );
  }
}
