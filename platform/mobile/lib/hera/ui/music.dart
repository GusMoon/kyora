/// **Música MP3**: el reproductor, el acceso a las enviadas y las canciones de la carpeta del teléfono.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../kyora/data/audioEngine.dart';
import '../../kyora/models/track.dart';
import '../../kyora/state/playerController.dart';
import '../../kyora/util/format.dart';
import '../app.dart' show HeraSession;
import '../state/heraState.dart';
import '../theme/widgets.dart';
import 'actions.dart';
import 'downloads.dart';
import 'shell.dart';
import 'song.dart';

class MusicTab extends StatefulWidget {
  const MusicTab({super.key});

  @override
  State<MusicTab> createState() => _MusicTabState();
}

class _MusicTabState extends State<MusicTab> {
  /// La carpeta elegida en las fichas (`null` = todas).
  String? _folder;

  @override
  Widget build(BuildContext context) {
    final state = HeraScope.of(context);
    final local = state.local;
    return ListenableBuilder(
      listenable: Listenable.merge([local, state.music, state.player, state.settings]),
      builder: (context, _) => AllSongs(
        local: local,
        builder: (context, all) {
          final folders = local.rootFolders;
          final chosen = folders.any((f) => f.uri == _folder) ? _folder : null;
          final songs = chosen == null ? all : _inside(state, all, chosen);
          final waiting = state.music.pendingCount;
          final showSongs = state.music.settings.hasTree && local.error == null && songs.isNotEmpty;
          // los encabezados son pocos; las canciones (cientos) se pintan solo las que se ven
          final header = <Widget>[
            _PlayerCard(songs: songs),
            // lo del servidor depende de la cuenta: sin ella se dice, y lo local sigue igual
            if (state.guest) ...[
              const SizedBox(height: 12),
              HeraCard(
                key: const Key('music-locked'),
                sand: true,
                onTap: HeraSession.of(context).signIn,
                child: Row(
                  children: [
                    const HeraIconBox(Icons.lock_rounded),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Canciones del servidor', style: hBody(14, weight: 700)),
                          Text('Llegan cuando entras con tu correo.', style: hBody(12, color: Hc.muted)),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, color: Hc.muted),
                  ],
                ),
              ),
            ],
            // solo cuando el servidor mandó algo que aún no se ha movido
            if (waiting > 0) ...[
              const SizedBox(height: 12),
              HeraList(
                children: [
                  HeraRow(
                    key: const Key('music-downloads'),
                    leading: const HeraIconBox(Icons.cloud_done_rounded),
                    title: 'Recién descargadas (Servidor)',
                    subtitle: waiting == 1 ? '1 canción lista para mover' : '$waiting canciones listas para mover',
                    trailing: Icon(Icons.chevron_right_rounded, color: Hc.wine),
                    onTap: () => heraPush<void>(context, const DownloadsScreen(), name: 'downloads'),
                  ),
                ],
              ),
            ],
            HeraSection(
              'Tus canciones (${all.length})',
              trailing: HeraLink(state.music.settings.hasTree ? 'Carpeta ${musicRoot(state)}' : 'Elegir carpeta', onTap: () => unawaited(_pickFolder(context, state))),
            ),
            if (!state.music.settings.hasTree)
              HeraEmpty(
                icon: Icons.library_music_rounded,
                text: 'Elige la carpeta del teléfono donde tienes tu música.',
                action: 'Elegir carpeta',
                onAction: () => unawaited(_pickFolder(context, state)),
              )
            else ...[
              HeraChips(
                labels: ['Todas', for (final f in folders) f.name],
                selected: chosen == null ? 0 : folders.indexWhere((f) => f.uri == chosen) + 1,
                onSelected: (i) => setState(() => _folder = i == 0 ? null : folders[i - 1].uri),
              ),
              const SizedBox(height: 10),
              if (local.error != null)
                HeraEmpty(icon: Icons.error_outline_rounded, text: local.error!, action: 'Elegir carpeta', onAction: () => unawaited(_pickFolder(context, state)))
              else if (songs.isEmpty)
                HeraCard(child: Text(local.loading ? 'Leyendo tu música…' : 'No hay canciones MP3 aquí.', style: hBody(13, color: Hc.muted))),
            ],
          ];
          return RefreshIndicator(
            onRefresh: () => Future.wait([local.refresh(), if (!state.guest) state.music.refresh()]),
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(padding: const EdgeInsets.fromLTRB(12, 12, 12, 0), sliver: SliverList(delegate: SliverChildListDelegate(header))),
                if (showSongs)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
                    sliver: SliverList.builder(
                      itemCount: songs.length,
                      itemBuilder: (context, i) => _Framed(first: i == 0, last: i == songs.length - 1, child: _SongRow(track: songs[i], queue: songs)),
                    ),
                  )
                else
                  const SliverToBoxAdapter(child: SizedBox(height: 14)),
              ],
            ),
          );
        },
      ),
    );
  }

  /// Las canciones que están en esa carpeta o en una de dentro. Las carpetas se miran una sola vez, no por canción.
  static List<Track> _inside(HeraState state, List<Track> all, String folder) {
    final albums = {folder, ...?state.local.foldersIn(folder)?.map((f) => f.uri)};
    return [for (final t in all) if (albums.contains(state.local.albumIdOf(t))) t];
  }

  Future<void> _pickFolder(BuildContext context, HeraState state) async {
    final picked = await state.music.pickFolder();
    if (picked == null) return;
    await state.music.updateSettings(state.music.settings.withTree(picked.uri, picked.name));
    await state.local.refresh();
    if (mounted) setState(() => _folder = null);
  }
}

/// Una fila de la lista larga, con el aspecto de una tarjeta: esquinas redondas arriba y abajo, y una línea entre filas.
class _Framed extends StatelessWidget {
  const _Framed({required this.first, required this.last, required this.child});

  final bool first;
  final bool last;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    const round = Radius.circular(16);
    final radius = BorderRadius.vertical(top: first ? round : Radius.zero, bottom: last ? round : Radius.zero);
    final line = BorderSide(color: Hc.line);
    final box = first || last
        ? DecoratedBox(
            decoration: ShapeDecoration(color: Hc.surface, shape: RoundedRectangleBorder(borderRadius: radius, side: line)),
            child: ClipRRect(borderRadius: radius, child: child),
          )
        : DecoratedBox(decoration: BoxDecoration(color: Hc.surface, border: Border(left: line, right: line, bottom: line)), child: child);
    // el borde de arriba de la última se encima con el de abajo de la anterior: una sola línea
    return last && !first ? Transform.translate(offset: const Offset(0, -1), child: box) : box;
  }
}

class _SongRow extends StatelessWidget {
  const _SongRow({required this.track, required this.queue});

  final Track track;
  final List<Track> queue;

  @override
  Widget build(BuildContext context) {
    final state = HeraScope.of(context);
    final parts = songParts(track);
    final current = state.player.current?.id == track.id;
    final length = state.local.durationOf(track);
    return HeraRow(
      key: Key('song-${track.fileName}'),
      selected: current,
      leading: current ? const HeraIconBox.wine(Icons.graphic_eq_rounded, size: 36) : const HeraIconBox.sand(Icons.music_note_rounded, size: 36),
      title: parts.title,
      subtitle: [if (parts.artist != null) parts.artist!, songFolder(state, track)].join(' · '),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(length == null ? humanSize(track.sizeBytes) : clock(length), style: hMono(11, color: Hc.ink)),
          InkWell(
            key: Key('song-more-${track.fileName}'),
            customBorder: const CircleBorder(),
            onTap: () => showSongActions(context, track),
            child: Padding(padding: EdgeInsets.all(4), child: Icon(Icons.more_vert_rounded, size: 18, color: Hc.muted)),
          ),
        ],
      ),
      onTap: () => unawaited(current ? state.player.toggle() : state.player.play(track, queue)),
      onLongPress: () => showSongActions(context, track),
    );
  }
}

class _PlayerCard extends StatelessWidget {
  const _PlayerCard({required this.songs});

  final List<Track> songs;

  @override
  Widget build(BuildContext context) {
    final state = HeraScope.of(context);
    final player = state.player;
    final track = player.current;
    final parts = track == null ? null : songParts(track);
    return HeraCard(
      sand: true,
      radius: 20,
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          Row(
            children: [
              const HeraTag('MP3 local', wine: true),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  track == null || !track.isLocal ? musicRoot(state) : songFolder(state, track),
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: hMono(11),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              SongArt(track, size: 76),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(parts?.title ?? 'Elige una canción', maxLines: 2, overflow: TextOverflow.ellipsis, style: hTitle(18)),
                    if (parts?.artist != null) Text(parts!.artist!, maxLines: 1, overflow: TextOverflow.ellipsis, style: hBody(13, color: Hc.muted)),
                    if (track != null) Text(_quality(track, player), style: hMono(11)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          SongProgress(player: player),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              IconButton(
                tooltip: 'Aleatorio',
                icon: Icon(Icons.shuffle_rounded, color: player.shuffle ? Hc.wine : Hc.muted),
                onPressed: () => unawaited(player.toggleShuffle()),
              ),
              HeraRoundButton(icon: Icons.skip_previous_rounded, tooltip: 'Anterior', onTap: track == null ? null : player.previous),
              HeraRoundButton(
                key: const Key('player-play'),
                icon: player.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                filled: true,
                size: 52,
                tooltip: player.playing ? 'Pausa' : 'Reproducir',
                onTap: () {
                  if (track != null) {
                    unawaited(player.toggle());
                  } else if (songs.isNotEmpty) {
                    unawaited(player.play(songs.first, songs));
                  }
                },
              ),
              HeraRoundButton(icon: Icons.skip_next_rounded, tooltip: 'Siguiente', onTap: track == null ? null : player.next),
              IconButton(
                tooltip: 'Repetir',
                icon: Icon(player.repeat == RepeatKind.one ? Icons.repeat_one_rounded : Icons.repeat_rounded, color: player.repeat == RepeatKind.off ? Hc.muted : Hc.wine),
                onPressed: () => unawaited(player.cycleRepeat()),
              ),
            ],
          ),
          if (player.error != null) Text(player.error!, textAlign: TextAlign.center, style: hBody(12, color: Hc.danger)),
        ],
      ),
    );
  }

  /// «320 kbps · 8,4 MB»: los kbps salen del peso y de lo que dura.
  static String _quality(Track track, PlayerController player) {
    final seconds = player.duration.inSeconds;
    final kbps = seconds > 0 && track.sizeBytes > 0 ? (track.sizeBytes * 8 / seconds / 1000).round() : null;
    return [if (kbps != null) '$kbps kbps', if (track.sizeBytes > 0) humanSize(track.sizeBytes)].join(' · ');
  }
}
