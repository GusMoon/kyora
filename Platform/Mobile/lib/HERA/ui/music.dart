/// **Música MP3**: el reproductor, el acceso a las enviadas y las canciones de la carpeta del teléfono.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../KYORA/data/audio_engine.dart';
import '../../KYORA/models/track.dart';
import '../../KYORA/state/player_controller.dart';
import '../../KYORA/util/format.dart';
import '../state/hera_state.dart';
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
      listenable: Listenable.merge([local, state.music, state.player]),
      builder: (context, _) => AllSongs(
        local: local,
        builder: (context, all) {
          final folders = local.rootFolders;
          final chosen = folders.any((f) => f.uri == _folder) ? _folder : null;
          final songs = chosen == null ? all : [for (final t in all) if (_inFolder(state, t, chosen)) t];
          final waiting = state.music.pendingCount;
          return RefreshIndicator(
            onRefresh: () => Future.wait([local.refresh(), state.music.refresh()]),
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                _PlayerCard(songs: songs),
                const SizedBox(height: 12),
                HeraList(
                  children: [
                    HeraRow(
                      key: const Key('music-downloads'),
                      leading: const HeraIconBox(Icons.cloud_done_rounded),
                      title: 'Recién descargadas (Servidor)',
                      subtitle: waiting == 0 ? 'No hay canciones por mover' : (waiting == 1 ? '1 canción lista para mover' : '$waiting canciones listas para mover'),
                      trailing: const Icon(Icons.chevron_right_rounded, color: Hc.wine),
                      onTap: () => heraPush<void>(context, const DownloadsScreen(), name: 'downloads'),
                    ),
                  ],
                ),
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
                    HeraCard(child: Text(local.loading ? 'Leyendo tu música…' : 'No hay canciones MP3 aquí.', style: hBody(13, color: Hc.muted)))
                  else
                    HeraList(children: [for (final track in songs) _SongRow(track: track, queue: songs)]),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  /// La canción está en esa carpeta o en una de dentro.
  static bool _inFolder(HeraState state, Track track, String folder) {
    final album = state.local.albumIdOf(track);
    return album == folder || (state.local.foldersIn(folder)?.any((f) => f.uri == album) ?? false);
  }

  Future<void> _pickFolder(BuildContext context, HeraState state) async {
    final picked = await state.music.pickFolder();
    if (picked == null) return;
    await state.music.updateSettings(state.music.settings.withTree(picked.uri, picked.name));
    await state.local.refresh();
    if (mounted) setState(() => _folder = null);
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
            child: const Padding(padding: EdgeInsets.all(4), child: Icon(Icons.more_vert_rounded, size: 18, color: Hc.muted)),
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
