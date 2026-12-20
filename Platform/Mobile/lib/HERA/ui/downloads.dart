/// **Recién descargadas (Servidor)**: las canciones que te mandan. Cada una se guarda («Mover») en la carpeta que elijas; las que ya
/// están en el teléfono se pueden cambiar de carpeta.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../KYORA/data/music_store.dart';
import '../../KYORA/models/track.dart';
import '../../KYORA/state/music_controller.dart';
import '../../KYORA/util/format.dart';
import '../state/hera_state.dart';
import '../theme/widgets.dart';
import 'actions.dart';
import 'move.dart';
import 'shell.dart';
import 'song.dart';

class DownloadsScreen extends StatefulWidget {
  const DownloadsScreen({super.key});

  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> {
  /// 0 todas, 1 sin carpeta, 2 en carpeta.
  int _filter = 0;

  @override
  Widget build(BuildContext context) {
    final state = HeraScope.of(context);
    final music = state.music;
    return ListenableBuilder(
      listenable: Listenable.merge([music, state.local, state.network]),
      builder: (context, _) => AllSongs(
        local: state.local,
        builder: (context, songs) {
          // ya está en el teléfono si se guardó o si hay un archivo con ese nombre
          final copies = {for (final t in songs) t.fileName: t};
          bool kept(Track t) => music.stateOf(t) == TrackState.saved || copies.containsKey(t.fileName);
          final all = music.tracks;
          final loose = [for (final t in all) if (!kept(t)) t];
          final filed = [for (final t in all) if (kept(t)) t];
          final shown = [all, loose, filed][_filter];
          final online = state.network.online;
          return HeraScaffold(
            header: const HeraBackHeader('Recién descargadas', trailing: HeraTag('Servidor', icon: Icons.cloud_done_rounded)),
            body: RefreshIndicator(
              onRefresh: music.refresh,
              child: ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  HeraCard(
                    sand: true,
                    child: Row(
                      children: [
                        const HeraIconBox.wine(Icons.dns_rounded),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(online ? 'Servidor · En línea' : 'Servidor · Sin conexión', style: hBody(14, weight: 700)),
                              Text(all.length == 1 ? '1 canción para ti' : '${all.length} canciones para ti', style: hBody(12, color: Hc.muted)),
                            ],
                          ),
                        ),
                        if (loose.isNotEmpty) HeraButton(key: const Key('downloads-all'), label: 'Mover todas', small: true, onTap: () => unawaited(_move(context, state, loose))),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  HeraChips(
                    labels: ['Todas (${all.length})', 'Sin carpeta (${loose.length})', 'En carpeta (${filed.length})'],
                    selected: _filter,
                    onSelected: (i) => setState(() => _filter = i),
                  ),
                  const SizedBox(height: 10),
                  if (music.error != null && !music.paused) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(music.error!, style: hBody(13, color: Hc.danger))),
                  if (shown.isEmpty)
                    HeraCard(child: Text(music.loading ? 'Buscando tus canciones…' : 'No hay canciones aquí.', style: hBody(13, color: Hc.muted)))
                  else
                    HeraList(children: [for (final track in shown) _row(context, state, track, copies[track.fileName], kept(track))]),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _row(BuildContext context, HeraState state, Track track, Track? copy, bool kept) {
    final parts = songParts(track);
    final busy = state.music.stateOf(track) == TrackState.saving;
    final failure = state.music.failureOf(track);
    final where = copy == null ? 'en el teléfono' : songFolder(state, copy);
    return HeraRow(
      key: Key('download-${track.id}'),
      leading: kept ? const HeraIconBox.sand(Icons.folder_open_rounded) : const HeraIconBox(Icons.cloud_outlined),
      title: parts.title,
      subtitle: failure ?? [if (parts.artist != null) parts.artist!, kept ? 'En servidor y $where' : 'En servidor (${humanSize(track.sizeBytes)})'].join(' · '),
      trailing: busy
          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
          : kept
          ? HeraButton(key: Key('download-change-${track.id}'), label: 'Cambiar', icon: Icons.swap_horiz_rounded, soft: true, small: true, onTap: copy == null ? null : () => unawaited(openSongMove(context, copy)))
          : HeraButton(key: Key('download-move-${track.id}'), label: 'Mover', icon: Icons.drive_file_move_rounded, soft: true, small: true, onTap: () => unawaited(_move(context, state, [track]))),
    );
  }

  Future<void> _move(BuildContext context, HeraState state, List<Track> tracks) async {
    if (!await ensureMusicFolder(context) || !context.mounted) return;
    final destinations = MusicDestinations(state);
    final one = tracks.length == 1 ? songParts(tracks.first) : null;
    final size = tracks.fold(0, (sum, t) => sum + t.sizeBytes);
    await heraPush<void>(
      context,
      MoveScreen(
        destinations: destinations,
        subject: one?.title ?? '${tracks.length} canciones',
        detail: [if (one?.artist != null) one!.artist!, humanSize(size)].join(' · '),
        place: 'En servidor · /Descargas',
        count: tracks.length == 1 ? '1 pista' : '${tracks.length} pistas',
        onConfirm: (target) async {
          final folder = destinations.folderOf(target);
          var done = 0;
          String? failure;
          for (final track in tracks) {
            // se baja y se guarda en la carpeta; en el servidor queda como recibida
            final notice = await state.music.moveToAlbum(track, LocalFolder(uri: folder ?? '', name: target.label), keepOnServer: true);
            if (state.music.stateOf(track) == TrackState.saved) {
              done++;
            } else {
              failure = notice;
            }
          }
          await state.local.afterExternalSave(folder);
          if (done == 0 && failure != null) throw TrackSaveException(failure);
          return done == 1 ? 'Guardada en ${target.label}.' : '$done canciones guardadas en ${target.label}.';
        },
      ),
    );
  }
}
