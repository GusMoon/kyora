/// Lo de una canción que se enseña en varias pantallas: su portada, su artista, la carpeta donde está y el avance.
library;

import 'dart:io';

import 'package:flutter/material.dart';

import '../../kyora/models/track.dart';
import '../../kyora/state/localMusicController.dart';
import '../../kyora/state/playerController.dart';
import '../../kyora/util/format.dart';
import '../state/heraState.dart';
import '../theme/widgets.dart';

/// El título sin el artista y el artista (si el archivo se llama «Artista - Título»).
({String? artist, String title}) songParts(Track track) => splitArtistTitle(track.title);

/// Cómo se llama la carpeta de música elegida, como ruta: «/Música».
String musicRoot(HeraState state) {
  final settings = state.music.settings;
  return settings.hasTree ? '/${settings.where}' : '/Música';
}

/// La carpeta donde está una canción del teléfono: «/Música/Indie».
String songFolder(HeraState state, Track track) {
  final local = state.local;
  final album = local.albumIdOf(track);
  final match = local.rootFolders.where((f) => f.uri == album).firstOrNull;
  if (match != null) return '${musicRoot(state)}/${match.name}';
  for (final folder in local.rootFolders) {
    final sub = local.foldersIn(folder.uri)?.where((f) => f.uri == album).firstOrNull;
    if (sub != null) return '${musicRoot(state)}/${folder.name}/${sub.name}';
  }
  return musicRoot(state);
}

/// La portada: la incrustada en el MP3, la de internet, o una nota.
class SongArt extends StatelessWidget {
  const SongArt(this.track, {super.key, this.size = 56, this.radius = 12});

  final Track? track;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final state = HeraScope.of(context);
    final empty = Container(width: size, height: size, color: Hc.surface, child: Icon(Icons.music_note_rounded, color: Hc.wine, size: size * 0.45));
    final file = state.player.coverFileOf(track);
    final url = track?.coverUrl;
    final Widget image = file != null
        ? Image.file(File(file), width: size, height: size, fit: BoxFit.cover, cacheWidth: 300, errorBuilder: (_, _, _) => empty)
        : url != null && url.startsWith('http')
        ? Image.network(url, width: size, height: size, fit: BoxFit.cover, errorBuilder: (_, _, _) => empty)
        : empty;
    return ClipRRect(borderRadius: BorderRadius.circular(radius), child: image);
  }
}

/// La línea de avance con los tiempos; se puede arrastrar para adelantar.
class SongProgress extends StatefulWidget {
  const SongProgress({super.key, required this.player});

  final PlayerController player;

  @override
  State<SongProgress> createState() => _SongProgressState();
}

class _SongProgressState extends State<SongProgress> {
  double? _dragging;

  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    return ValueListenableBuilder<Duration>(
      valueListenable: player.positionListenable,
      builder: (context, position, _) {
        final total = player.duration.inMilliseconds;
        final value = _dragging ?? (total <= 0 ? 0.0 : (position.inMilliseconds / total).clamp(0.0, 1.0));
        final shown = _dragging == null ? position : player.duration * _dragging!;
        return Column(
          children: [
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 5,
                activeTrackColor: Hc.wine,
                inactiveTrackColor: Hc.sandLine,
                thumbColor: Hc.wine,
                overlayShape: SliderComponentShape.noOverlay,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
              ),
              child: SizedBox(
                height: 24,
                child: Slider(
                  value: value,
                  onChanged: total <= 0 ? null : (v) => setState(() => _dragging = v),
                  onChangeEnd: (v) {
                    player.seek(player.duration * v);
                    setState(() => _dragging = null);
                  },
                ),
              ),
            ),
            Row(
              children: [
                Text(clock(shown), style: hMono(11)),
                const Spacer(),
                Text(total <= 0 ? '--:--' : clock(player.duration), style: hMono(11)),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// Todas las canciones de la carpeta elegida. Se vuelve a leer cuando cambia algo.
class AllSongs extends StatefulWidget {
  const AllSongs({super.key, required this.local, required this.builder});

  final LocalMusicController local;
  final Widget Function(BuildContext context, List<Track> songs) builder;

  @override
  State<AllSongs> createState() => _AllSongsState();
}

class _AllSongsState extends State<AllSongs> {
  List<Track> _songs = const [];
  bool _reading = false;
  bool _again = false;

  @override
  void initState() {
    super.initState();
    widget.local.addListener(_read);
    _songs = widget.local.knownTracks();
    _read();
  }

  @override
  void dispose() {
    widget.local.removeListener(_read);
    super.dispose();
  }

  Future<void> _read() async {
    if (_reading) {
      _again = true;
      return;
    }
    _reading = true;
    try {
      final songs = await widget.local.allTracks();
      // las duraciones y portadas avisan muchas veces: solo se redibuja si cambió la lista de canciones
      if (mounted && !_same(songs, _songs)) setState(() => _songs = songs);
    } finally {
      _reading = false;
      if (_again && mounted) {
        _again = false;
        await _read();
      }
    }
  }

  static bool _same(List<Track> a, List<Track> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _songs);
}
