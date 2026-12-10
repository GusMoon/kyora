import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/audio_engine.dart' show RepeatKind;
import '../../data/favorites_store.dart';
import '../../models/album_entry.dart';
import '../../models/track.dart';
import '../../state/local_music_controller.dart';
import '../../state/music_controller.dart';
import '../../state/player_controller.dart';
import '../../theme.dart';
import '../../util/format.dart';
import '../../util/picker.dart';
import '../admin_music_dialogs.dart';
import '../album_options.dart' show RateMeter;
import '../cover_picker.dart';
import '../folder_settings.dart';
import '../holo/holo.dart';
import '../holo/holo_icons.dart';
import '../holo/holo_menu.dart';
import '../holo/holo_panel.dart';
import '../music_actions.dart';

/// **Music**, en horizontal: a la **izquierda el carrusel de álbumes** en perspectiva (el del centro de frente; los de los lados girados y
/// en sombra; cada uno un paralelogramo con su portada y el nombre en una banda), a la **derecha las canciones del álbum del centro**
/// (número, título, artista y duración; la que suena, en el acento) y **abajo la barra de lo que suena** (portada, título, tiempo, anterior,
/// pausa, siguiente, favorita, aleatorio, repetir y una línea de avance luminosa que se toca o se arrastra).
///
/// * Deslizar mueve el carrusel y la lista cambia al álbum del centro; tocar un álbum de un lado lo trae al centro; tocar el del centro lo
///   pone a sonar (o pausa si ya suena).
/// * **Dos toques en un álbum** lo ponen **en aleatorio** o **en orden**, según Config › Música.
/// * **Mantener un álbum** abre sus opciones; mantener una canción, las suyas (favorita, cambiar nombre, mover, borrar).
/// * **Al entrar**, si no suena nada se pone el aleatorio entre todos los álbumes (y si estaba en pausa, sigue), salvo que en Config se apague.
///
/// La música sigue al salir: en la barra de arriba queda lo que suena (la pone `MobileShell`).
class MusicSection extends StatefulWidget {
  const MusicSection({super.key, required this.controller, this.player, this.local, this.favorites, this.pickCover = pickCoverImage});

  final MusicController controller;
  final PlayerController? player;
  final LocalMusicController? local;
  final FavoritesController? favorites;
  final Future<String?> Function() pickCover;

  @override
  State<MusicSection> createState() => _MusicSectionState();
}

class _MusicSectionState extends State<MusicSection> {
  late final PageController _pages = PageController(viewportFraction: 0.34, initialPage: _initialPage());
  StreamSubscription<String>? _notices;
  int _focused = 0;

  /// Ya se miró si había que empezar a sonar (una vez por visita), y se están reuniendo las canciones para el aleatorio.
  bool _autoChecked = false;
  bool _preparing = false;

  @override
  void initState() {
    super.initState();
    _focused = _initialPage();
    _notices = widget.controller.notices.listen((text) {
      if (mounted) holoToast(context, text);
    });
    // las canciones del álbum del centro, para la lista de la derecha
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_readFocused());
    });
  }

  @override
  void dispose() {
    unawaited(_notices?.cancel());
    _pages.dispose();
    super.dispose();
  }

  // ---------- los álbumes ----------

  List<AlbumEntry> _albums() {
    final local = widget.local;
    final broken = local != null && local.atRoot && local.error != null;
    return [
      const AlbumEntry(id: 'received', title: 'Enviadas desde la PC'),
      if (local != null && local.hasFolder && !broken) ...[
        AlbumEntry(id: 'root', title: local.folderName),
        for (final folder in local.rootFolders) AlbumEntry(id: folder.uri, title: folder.name, folder: folder),
      ],
    ];
  }

  /// El álbum de la canción que suena (para abrir el carrusel en él).
  String? _albumOf(Track? track) {
    if (track == null) return null;
    if (!track.isLocal) return 'received';
    return widget.local?.albumIdOf(track);
  }

  int _initialPage() {
    final id = _albumOf(widget.player?.current);
    if (id == null) return widget.local?.hasFolder ?? false ? 1 : 0;
    final at = _albums().indexWhere((a) => a.id == id);
    return at < 0 ? 0 : at;
  }

  /// Las canciones de un álbum, si ya se leyeron.
  List<Track>? _songs(AlbumEntry e) {
    if (e.received) return widget.controller.tracks;
    final local = widget.local;
    if (local == null) return const [];
    return local.tracksIn(e.dirUri) ?? (local.currentUri == e.dirUri && !local.loading ? local.songs : null);
  }

  /// Pone al controlador en la carpeta del álbum para que la lea (si no se leyó ya por adelantado).
  Future<void> _read(AlbumEntry e) async {
    final local = widget.local;
    if (local == null || e.received || _songs(e) != null) return;
    if (!local.atRoot) await local.goTo(0);
    if (e.folder != null) await local.open(e.folder!);
  }

  ({String? file, String? url}) _coverOf(AlbumEntry e) {
    final file = widget.local?.albumArt(e.id);
    if (file != null) return (file: file, url: null);
    if (e.received) return (file: null, url: widget.controller.tracks.where((t) => t.coverUrl != null).firstOrNull?.coverUrl);
    return (file: null, url: null);
  }

  // ---------- sonar ----------

  /// Al entrar: si no suena nada, el aleatorio entre todos los álbumes; si estaba en pausa, sigue (según «Reproducir al entrar»).
  void _autoPlay() {
    if (_autoChecked || widget.controller.loading) return;
    _autoChecked = true;
    final player = widget.player;
    if (player == null || !widget.controller.settings.autoShuffle) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (player.current == null) {
        unawaited(_shuffleAll());
      } else if (!player.playing) {
        unawaited(player.resume());
      }
    });
  }

  Future<void> _shuffleAll() async {
    final player = widget.player;
    if (player == null || _preparing) return;
    setState(() => _preparing = true);
    try {
      final mine = widget.local == null ? const <Track>[] : await widget.local!.allTracks();
      final all = [...widget.controller.tracks, ...mine];
      if (all.isEmpty) {
        if (mounted) holoToast(context, 'Aún no hay canciones para sonar.');
        return;
      }
      await player.playShuffled(all);
    } finally {
      if (mounted) setState(() => _preparing = false);
    }
  }

  /// Las lecturas van en fila: al deslizar rápido no se pisan (cada una lee el álbum que esté en el centro cuando le toca).
  Future<void> _reading = Future.value();

  /// Lee las canciones del álbum del centro (si aún no se leyeron).
  Future<void> _readFocused() => _reading = _reading.then((_) async {
    if (!mounted) return;
    final albums = _albums();
    await _read(albums[_focused.clamp(0, albums.length - 1)]);
  }).catchError((Object _) {});

  void _onPage(int index) {
    setState(() => _focused = index);
    unawaited(_readFocused());
  }

  /// Dos toques: el álbum entero, en aleatorio o en orden (según Config › Música).
  Future<void> _playAlbumWhole(AlbumEntry e, int index) async {
    final player = widget.player;
    if (player == null) return;
    unawaited(HapticFeedback.selectionClick());
    if (index != _focused) _focus(index);
    await _read(e);
    final songs = _songs(e) ?? const <Track>[];
    if (!mounted) return;
    if (songs.isEmpty) return holoToast(context, 'Este álbum no tiene canciones.');
    if (widget.controller.settings.albumShuffle) return player.playAlbumShuffled(songs);
    if (player.shuffle) await player.toggleShuffle();
    await player.play(songs.first, songs);
  }

  Future<void> _playAlbum(AlbumEntry e) async {
    final player = widget.player;
    if (player == null) return;
    if (_albumOf(player.current) == e.id) return player.toggle();
    await _read(e);
    final songs = _songs(e) ?? const [];
    if (!mounted) return;
    if (songs.isEmpty) return holoToast(context, 'Este álbum no tiene canciones.');
    await player.play(songs.first, songs);
  }

  void _focus(int index) {
    if (!_pages.hasClients) return;
    unawaited(_pages.animateToPage(index, duration: Holo.medium, curve: Curves.easeOutCubic));
  }

  /// Mantener un álbum: lo trae al centro y abre sus opciones.
  Future<void> _holdAlbum(AlbumEntry e, int index) async {
    unawaited(HapticFeedback.selectionClick());
    if (index != _focused) _focus(index);
    await _read(e);
    if (mounted) await _albumMenu(e);
  }

  // ---------- opciones ----------

  MusicActions? _actions() {
    final local = widget.local;
    if (local == null) return null;
    return MusicActions(local: local, player: widget.player, dialogs: AdminMusicDialogs(this));
  }

  Future<void> _albumMenu(AlbumEntry e) async {
    final songs = _songs(e) ?? const <Track>[];
    final choice = await showHoloMenu<String>(
      context,
      title: e.title,
      items: [
        if (songs.isNotEmpty) const HoloMenuItem(value: 'shuffle', label: 'Aleatorio de este álbum', glyph: HoloGlyph.shuffle),
        const HoloMenuItem(value: 'all', label: 'Aleatorio de todo', glyph: HoloGlyph.shuffle),
        const HoloMenuItem(value: 'speed', label: 'Velocidad y tono', glyph: HoloGlyph.speed),
        if (widget.local != null) const HoloMenuItem(value: 'cover', label: 'Cambiar la portada', glyph: HoloGlyph.image),
        if (e.folder != null) const HoloMenuItem(value: 'rename', label: 'Cambiar el nombre', glyph: HoloGlyph.edit),
        if (widget.local?.hasFolder ?? false) const HoloMenuItem(value: 'new', label: 'Nuevo álbum', glyph: HoloGlyph.plus),
        const HoloMenuItem(value: 'folder', label: 'Carpeta de la música', glyph: HoloGlyph.folder),
        const HoloMenuItem(value: 'refresh', label: 'Volver a leer', glyph: HoloGlyph.refresh),
        if (e.folder != null) const HoloMenuItem(value: 'delete', label: 'Borrar el álbum', glyph: HoloGlyph.trash, danger: true),
      ],
    );
    if (!mounted || choice == null) return;
    final local = widget.local;
    switch (choice) {
      case 'shuffle':
        await widget.player?.playAlbumShuffled(songs);
      case 'all':
        await _shuffleAll();
      case 'speed':
        await _speed();
      case 'cover':
        if (local != null) await changeAlbumCover(context, local: local, albumId: e.id, title: e.title, pickCover: widget.pickCover);
      case 'rename':
        await _actions()?.renameAlbum(e);
      case 'new':
        await _actions()?.newAlbum();
      case 'folder':
        await showFolderSettings(context, widget.controller);
      case 'refresh':
        await Future.wait([widget.controller.refresh(), ?local?.refresh()]);
      case 'delete':
        await _actions()?.deleteAlbum(e);
    }
  }

  Future<void> _songMenu(Track track, AlbumEntry album) async {
    final favorites = widget.favorites;
    final favorite = favorites?.isFavorite(track.durationKey) ?? false;
    final named = splitArtistTitle(track.title);
    final choice = await showHoloMenu<String>(
      context,
      title: named.title,
      subtitle: named.artist,
      items: [
        const HoloMenuItem(value: 'play', label: 'Poner ahora', glyph: HoloGlyph.play),
        if (favorites != null) HoloMenuItem(value: 'fav', label: favorite ? 'Quitar de favoritas' : 'Favorita', glyph: favorite ? HoloGlyph.heartFull : HoloGlyph.heart),
        if (track.isLocal && widget.local != null) ...const [
          HoloMenuItem(value: 'rename', label: 'Cambiar el nombre', glyph: HoloGlyph.edit),
          HoloMenuItem(value: 'move', label: 'Mover a otro álbum', glyph: HoloGlyph.folder),
          HoloMenuItem(value: 'delete', label: 'Borrar la canción', glyph: HoloGlyph.trash, danger: true),
        ],
      ],
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'play':
        await widget.player?.play(track, _songs(album) ?? [track]);
      case 'fav':
        await favorites?.toggle(track.durationKey);
      case 'rename':
        await _actions()?.renameTrack(track);
      case 'move':
        await _actions()?.moveTrack(track);
      case 'delete':
        await _actions()?.deleteTrack(track, title: named.title);
    }
  }

  /// La velocidad y el tono de lo que suena, cada uno con su deslizador (de 0,5× a 1,5×).
  Future<void> _speed() {
    final player = widget.player;
    if (player == null) return Future.value();
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Cerrar',
      barrierColor: Colors.black.withValues(alpha: 0.55),
      pageBuilder: (context, _, _) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Material(
            type: MaterialType.transparency,
            child: HoloPanel(
              key: const Key('music-speed'),
              padding: const EdgeInsets.all(18),
              child: ListenableBuilder(
                listenable: player,
                builder: (context, _) {
                  final c = context.colors;
                  Widget slider(String label, double value, Future<void> Function(double) set, Key key) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Text(label, style: Holo.label(size: 11, color: c.dim, glow: false)),
                          const Spacer(),
                          Text(RateMeter.label(value), style: Holo.mono(size: 14, color: c.accent)),
                        ],
                      ),
                      Slider(
                        key: key,
                        value: value,
                        min: PlayerController.minRate,
                        max: PlayerController.maxRate,
                        divisions: ((PlayerController.maxRate - PlayerController.minRate) / RateMeter.step).round(),
                        onChanged: (v) => unawaited(set(v)),
                      ),
                    ],
                  );
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('VELOCIDAD Y TONO', style: Holo.label(size: 13, color: c.accent)),
                      const SizedBox(height: 14),
                      slider('VELOCIDAD', player.rate, player.setRate, const Key('music-rate')),
                      slider('TONO', player.pitch, player.setPitch, const Key('music-pitch')),
                      Align(
                        alignment: Alignment.centerRight,
                        child: HoloTextButton(
                          label: 'Normal',
                          onTap: () {
                            unawaited(player.setRate(1));
                            unawaited(player.setPitch(1));
                          },
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ---------- pantalla ----------

  @override
  Widget build(BuildContext context) {
    final local = widget.local;
    return ListenableBuilder(
      listenable: Listenable.merge([widget.controller, ?local, ?widget.favorites, ?widget.player]),
      builder: (context, _) {
        _autoPlay();
        final albums = _albums();
        final focused = albums[_focused.clamp(0, albums.length - 1)];
        final noFolder = local != null && !local.hasFolder;
        final broken = local != null && local.atRoot && local.error != null;
        final player = widget.player;
        final current = player?.current;
        final playingAlbum = _albumOf(current);
        final currentAlbum = albums.where((a) => a.id == playingAlbum).firstOrNull;
        final albumCover = currentAlbum == null ? null : _coverOf(currentAlbum);
        return Column(
          key: const Key('music-section'),
          children: [
            Expanded(
              child: Row(
                children: [
                  // los álbumes, a la izquierda
                  Expanded(
                    flex: 11,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: RepaintBoundary(
                            child: _Carousel(
                              controller: _pages,
                              albums: albums,
                              focused: _focused,
                              playing: playingAlbum,
                              coverOf: _coverOf,
                              onPage: _onPage,
                              onTap: (i) => i == _focused ? unawaited(_playAlbum(albums[i])) : _focus(i),
                              onDoubleTap: (i) => unawaited(_playAlbumWhole(albums[i], i)),
                              onLongPress: (i) => unawaited(_holdAlbum(albums[i], i)),
                            ),
                          ),
                        ),
                        if (noFolder || broken)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 2,
                            child: Center(
                              child: HoloTextButton(
                                key: const Key('music-choose-folder'),
                                label: noFolder ? 'Elegir la carpeta de tu música' : (local.error ?? 'Reintentar'),
                                glyph: HoloGlyph.folder,
                                onTap: () => unawaited(noFolder || local.folderLost ? showFolderSettings(context, widget.controller) : local.refresh()),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  // las canciones del álbum del centro, a la derecha
                  Expanded(
                    flex: 10,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(0, 6, 14, 6),
                      child: _Playlist(
                        album: focused,
                        songs: _songs(focused),
                        player: player,
                        local: local,
                        favorites: widget.favorites,
                        onPlay: (track) => unawaited(player?.play(track, _songs(focused) ?? [track])),
                        onSongMenu: (track) => unawaited(_songMenu(track, focused)),
                        onAlbumMenu: () => unawaited(_albumMenu(focused)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (player != null)
              _NowBar(
                player: player,
                favorites: widget.favorites,
                preparing: _preparing,
                cover: current == null
                    ? null
                    : albumCover != null && (albumCover.file != null || albumCover.url != null)
                    ? albumCover
                    : (file: null, url: current.coverUrl),
                onShuffleAll: _shuffleAll,
              ),
          ],
        );
      },
    );
  }
}

/// El carrusel de álbumes en perspectiva. Los de los lados se apagan con una sombra pintada encima (sin `Opacity`, que obliga a
/// pintar aparte cada página en cada fotograma).
class _Carousel extends StatelessWidget {
  const _Carousel({
    required this.controller,
    required this.albums,
    required this.focused,
    required this.playing,
    required this.coverOf,
    required this.onPage,
    required this.onTap,
    required this.onDoubleTap,
    required this.onLongPress,
  });

  final PageController controller;
  final List<AlbumEntry> albums;
  final int focused;
  final String? playing;
  final ({String? file, String? url}) Function(AlbumEntry) coverOf;
  final ValueChanged<int> onPage;
  final ValueChanged<int> onTap;
  final ValueChanged<int> onDoubleTap;
  final ValueChanged<int> onLongPress;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final height = (box.maxHeight * 0.88).clamp(110.0, 340.0);
        final width = height * 0.82;
        return PageView.builder(
          key: const Key('music-carousel'),
          controller: controller,
          onPageChanged: onPage,
          itemCount: albums.length,
          itemBuilder: (context, i) => AnimatedBuilder(
            animation: controller,
            builder: (context, child) {
              final page = controller.hasClients && controller.position.haveDimensions ? (controller.page ?? focused.toDouble()) : focused.toDouble();
              final delta = (i - page).clamp(-3.0, 3.0);
              final distance = delta.abs();
              final scale = (1 - distance * 0.17).clamp(0.55, 1.0);
              final transform = Matrix4.identity()
                ..setEntry(3, 2, 0.0011)
                ..rotateY(-delta.clamp(-1.0, 1.0) * 0.62)
                ..scaleByDouble(scale, scale, 1, 1);
              return Transform(
                alignment: Alignment.center,
                transform: transform,
                child: CustomPaint(foregroundPainter: _ShadePainter((distance * 0.32).clamp(0.0, 0.85), Size(width, height)), child: child),
              );
            },
            child: Center(
              child: OverflowBox(
                maxWidth: width,
                child: SizedBox(
                  width: width,
                  height: height,
                  child: HoloTap(
                    key: Key('album-${albums[i].id}'),
                    onTap: () => onTap(i),
                    onDoubleTap: () => onDoubleTap(i),
                    onLongPress: () => onLongPress(i),
                    builder: (context, _) => AlbumCard(album: albums[i], cover: coverOf(albums[i]), active: i == focused, playing: playing == albums[i].id),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// La sombra de un álbum lejos del centro: el mismo paralelogramo, relleno de negro translúcido.
class _ShadePainter extends CustomPainter {
  _ShadePainter(this.fade, this.card);

  final double fade;

  /// El tamaño de la tarjeta, que va centrada en la página.
  final Size card;

  @override
  void paint(Canvas canvas, Size size) {
    if (fade <= 0.01) return;
    final path = const SkewClipper(skew: AlbumCard.skew, radius: 12).getClip(card).shift(Offset((size.width - card.width) / 2, (size.height - card.height) / 2));
    canvas.drawPath(path, Paint()..color = Colors.black.withValues(alpha: fade));
  }

  @override
  bool shouldRepaint(covariant _ShadePainter old) => old.fade != fade || old.card != card;
}

/// Una tarjeta de álbum: un **paralelogramo** con la portada de fondo y el nombre en una banda translúcida abajo; con un filo del acento.
class AlbumCard extends StatelessWidget {
  const AlbumCard({super.key, required this.album, required this.cover, this.active = false, this.playing = false});

  final AlbumEntry album;
  final ({String? file, String? url}) cover;
  final bool active;
  final bool playing;

  static const skew = 0.12;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final image = cover.file != null
        ? Image.file(File(cover.file!), fit: BoxFit.cover, gaplessPlayback: true, cacheWidth: 600, errorBuilder: (_, _, _) => _placeholder(c))
        : cover.url != null
        ? Image.network(cover.url!, fit: BoxFit.cover, gaplessPlayback: true, cacheWidth: 600, errorBuilder: (_, _, _) => _placeholder(c))
        : _placeholder(c);
    return CustomPaint(
      foregroundPainter: SkewEdgePainter(color: c.accent, skew: skew, radius: 12, active: active),
      child: ClipPath(
        clipper: const SkewClipper(skew: skew, radius: 12),
        child: Stack(
          fit: StackFit.expand,
          children: [
            image,
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.fromLTRB(26, 10, 26, 12),
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.5)),
                child: Row(
                  children: [
                    if (playing) ...[HoloIcon(HoloGlyph.audio, size: 16, color: c.accent), const SizedBox(width: 8)],
                    Expanded(
                      child: Text(album.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.text(size: 15, weight: FontWeight.w600, color: Colors.white)),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _placeholder(KyoraColors c) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.accent.withValues(alpha: 0.35), Holo.deep]),
    ),
    child: Center(child: HoloIcon(album.received ? HoloGlyph.download : HoloGlyph.music, size: 54, color: c.ink.withValues(alpha: 0.8))),
  );
}

/// La barra de lo que suena, abajo: portada, título y artista, el tiempo, la línea de avance (se toca o se arrastra) y los botones
/// (favorita, anterior, pausa, siguiente, aleatorio y repetir).
class _NowBar extends StatelessWidget {
  const _NowBar({required this.player, required this.favorites, required this.preparing, required this.cover, required this.onShuffleAll});

  final PlayerController player;
  final FavoritesController? favorites;
  final bool preparing;
  final ({String? file, String? url})? cover;
  final Future<void> Function() onShuffleAll;

  static const height = 62.0;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final track = player.current;
    final named = track == null ? null : splitArtistTitle(track.title);
    final favorite = track != null && (favorites?.isFavorite(track.durationKey) ?? false);
    return Container(
      key: const Key('music-bar'),
      height: height,
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
      decoration: BoxDecoration(
        color: Holo.deep.withValues(alpha: 0.55),
        border: Border(top: BorderSide(color: c.accent.withValues(alpha: 0.35))),
      ),
      child: Row(
        children: [
          _CoverThumb(cover: cover, size: 46),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        named?.title ?? (preparing ? 'Preparando…' : 'Elige un álbum'),
                        key: const Key('music-title'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Holo.text(size: 14, weight: FontWeight.w700, color: c.ink),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _Times(player: player),
                  ],
                ),
                Text(
                  (named?.artist ?? track?.playlist ?? (track == null ? 'Dos toques en un álbum lo ponen' : 'Kyora')).toUpperCase(),
                  key: const Key('music-artist'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Holo.label(size: 8.5, color: c.dim, spacing: 1.2, glow: false),
                ),
                const SizedBox(height: 3),
                _Progress(player: player),
              ],
            ),
          ),
          const SizedBox(width: 10),
          HoloIconButton(
            key: const Key('music-favorite'),
            size: 36,
            icon: HoloIcon(favorite ? HoloGlyph.heartFull : HoloGlyph.heart, size: 17, color: favorite ? c.accent : c.ink),
            onTap: track == null || favorites == null ? null : () => unawaited(favorites!.toggle(track.durationKey)),
            tooltip: 'Favorita',
          ),
          HoloIconButton(key: const Key('music-prev'), size: 38, icon: HoloIcon(HoloGlyph.prev, size: 18, color: c.ink), onTap: track == null ? null : () => unawaited(player.previous()), tooltip: 'Anterior'),
          const SizedBox(width: 2),
          HoloIconButton(
            key: const Key('music-play'),
            size: 46,
            ring: true,
            active: player.playing,
            icon: HoloIcon(player.playing ? HoloGlyph.pause : HoloGlyph.play, size: 20, color: c.ink),
            onTap: track == null ? () => unawaited(onShuffleAll()) : () => unawaited(player.toggle()),
            tooltip: player.playing ? 'Pausa' : 'Reproducir',
          ),
          const SizedBox(width: 2),
          HoloIconButton(key: const Key('music-next'), size: 38, icon: HoloIcon(HoloGlyph.next, size: 18, color: c.ink), onTap: track == null ? null : () => unawaited(player.next()), tooltip: 'Siguiente'),
          HoloIconButton(
            key: const Key('music-shuffle'),
            size: 36,
            active: player.shuffle,
            icon: HoloIcon(HoloGlyph.shuffle, size: 17, color: player.shuffle ? c.accent : c.ink),
            onTap: track == null ? () => unawaited(onShuffleAll()) : () => unawaited(player.toggleShuffle()),
            tooltip: 'Aleatorio',
          ),
          HoloIconButton(
            key: const Key('music-repeat'),
            size: 36,
            active: player.repeat != RepeatKind.off,
            icon: Stack(
              clipBehavior: Clip.none,
              children: [
                HoloIcon(HoloGlyph.repeat, size: 17, color: player.repeat == RepeatKind.off ? c.ink : c.accent),
                if (player.repeat == RepeatKind.one)
                  Positioned(right: -5, top: -6, child: Text('1', key: const Key('music-repeat-one'), style: Holo.mono(size: 9, color: c.accent, weight: FontWeight.w700))),
              ],
            ),
            onTap: () => unawaited(player.cycleRepeat()),
            tooltip: switch (player.repeat) {
              RepeatKind.off => 'Repetir',
              RepeatKind.all => 'Repetir esta',
              RepeatKind.one => 'No repetir',
            },
          ),
        ],
      ),
    );
  }
}

/// «1:23 / 4:05»: se redibuja solo con la posición, no la barra entera.
class _Times extends StatelessWidget {
  const _Times({required this.player});

  final PlayerController player;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ValueListenableBuilder<Duration>(
      valueListenable: player.positionListenable,
      builder: (context, position, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(clock(position), key: const Key('music-position'), style: Holo.mono(size: 11, color: c.ink)),
          Text(' / ${clock(player.duration)}', key: const Key('music-total'), style: Holo.mono(size: 11, color: c.dim)),
        ],
      ),
    );
  }
}

/// La línea de avance luminosa. Se toca o se arrastra para mover la canción.
class _Progress extends StatelessWidget {
  const _Progress({required this.player});

  final PlayerController player;

  @override
  Widget build(BuildContext context) {
    final accent = context.colors.accent;
    return LayoutBuilder(
      builder: (context, box) {
        void seekAt(double dx) {
          final total = player.duration;
          if (total <= Duration.zero) return;
          unawaited(player.seek(total * (dx / box.maxWidth).clamp(0.0, 1.0)));
        }

        return GestureDetector(
          key: const Key('music-progress'),
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => seekAt(d.localPosition.dx),
          onHorizontalDragUpdate: (d) => seekAt(d.localPosition.dx),
          child: SizedBox(
            height: 12,
            child: RepaintBoundary(
              child: ValueListenableBuilder<Duration>(
                valueListenable: player.positionListenable,
                builder: (context, position, _) {
                  final total = player.duration;
                  final ratio = total.inMilliseconds <= 0 ? 0.0 : (position.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
                  return CustomPaint(painter: GlowLinePainter(ratio: ratio, color: accent), size: Size.infinite);
                },
              ),
            ),
          ),
        );
      },
    );
  }
}

/// La línea de avance: el carril tenue, lo recorrido con un brillo hecho de trazos anchos y translúcidos (sin difuminar) y un punto
/// en la cabeza.
class GlowLinePainter extends CustomPainter {
  GlowLinePainter({required this.ratio, required this.color});

  final double ratio;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    canvas.drawLine(Offset(0, y), Offset(size.width, y), Paint()..color = color.withValues(alpha: 0.18)..strokeWidth = 2);
    if (ratio <= 0) return;
    final x = size.width * ratio;
    for (final (width, alpha) in const [(8.0, 0.10), (5.0, 0.18), (2.0, 1.0)]) {
      canvas.drawLine(
        Offset(0, y),
        Offset(x, y),
        Paint()
          ..color = color.withValues(alpha: alpha)
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round,
      );
    }
    canvas.drawCircle(Offset(x, y), 5, Paint()..color = color.withValues(alpha: 0.25));
    canvas.drawCircle(Offset(x, y), 2.8, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant GlowLinePainter old) => old.ratio != ratio || old.color != color;
}

/// La portada pequeña de lo que suena (o un recuadro con una nota si no hay).
class _CoverThumb extends StatelessWidget {
  const _CoverThumb({required this.cover, required this.size});

  final ({String? file, String? url})? cover;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final placeholder = DecoratedBox(
      decoration: BoxDecoration(color: c.accent.withValues(alpha: 0.12)),
      child: Center(child: HoloIcon(HoloGlyph.music, size: size * 0.42, color: c.accent, glow: false)),
    );
    final cacheSize = (size * 3).round();
    final art = cover;
    final image = art?.file != null
        ? Image.file(File(art!.file!), fit: BoxFit.cover, gaplessPlayback: true, cacheWidth: cacheSize, errorBuilder: (_, _, _) => placeholder)
        : art?.url != null
        ? Image.network(art!.url!, fit: BoxFit.cover, gaplessPlayback: true, cacheWidth: cacheSize, errorBuilder: (_, _, _) => placeholder)
        : placeholder;
    return Container(
      key: const Key('music-cover'),
      width: size,
      height: size,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(9), border: Border.all(color: c.accent.withValues(alpha: 0.6))),
      clipBehavior: Clip.antiAlias,
      child: image,
    );
  }
}

/// Las canciones del álbum del centro (a la derecha): número, título, artista y duración; la que suena va en el acento. Tocar una la
/// pone; mantenerla abre sus opciones. El `⋯` lleva las del álbum.
class _Playlist extends StatelessWidget {
  const _Playlist({
    required this.album,
    required this.songs,
    required this.player,
    required this.local,
    required this.favorites,
    required this.onPlay,
    required this.onSongMenu,
    required this.onAlbumMenu,
  });

  final AlbumEntry album;
  final List<Track>? songs;
  final PlayerController? player;
  final LocalMusicController? local;
  final FavoritesController? favorites;
  final ValueChanged<Track> onPlay;
  final ValueChanged<Track> onSongMenu;
  final VoidCallback onAlbumMenu;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final list = songs;
    return HoloPanel(
      key: const Key('music-playlist'),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 4),
      radius: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              HoloIcon(HoloGlyph.music, size: 16, color: c.accent, glow: false),
              const SizedBox(width: 8),
              Expanded(
                child: Text(album.title.toUpperCase(), key: const Key('music-playlist-title'), maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.label(size: 11, color: c.ink, glow: false)),
              ),
              if (list != null && list.isNotEmpty)
                Text('${list.length} ${list.length == 1 ? 'CANCIÓN' : 'CANCIONES'}', style: Holo.label(size: 8.5, color: c.dim, spacing: 1.2, glow: false)),
              HoloIconButton(key: const Key('music-album-menu'), size: 32, icon: HoloIcon(HoloGlyph.more, size: 16, color: c.ink), onTap: onAlbumMenu, tooltip: 'Opciones del álbum'),
            ],
          ),
          const HoloLine(glow: false),
          Expanded(
            child: list == null
                ? Center(child: Text('LEYENDO…', style: Holo.label(size: 10, color: c.dim)))
                : list.isEmpty
                ? Center(
                    child: Text(album.received ? 'Aún no te han mandado canciones.' : 'Este álbum no tiene canciones.', style: Holo.text(size: 13, color: c.dim)),
                  )
                : ListView.builder(
                    key: const Key('music-songs'),
                    padding: const EdgeInsets.only(right: 8, top: 2),
                    itemCount: list.length,
                    itemExtent: 44,
                    itemBuilder: (context, i) {
                      final track = list[i];
                      final current = player?.current?.id == track.id;
                      final named = splitArtistTitle(track.title);
                      final duration = local?.durationOf(track) ?? player?.durationOf(track) ?? (current ? player?.duration : null);
                      final color = current ? c.accent : c.ink;
                      return HoloTap(
                        key: Key('song-$i'),
                        onTap: () => onPlay(track),
                        onLongPress: () => onSongMenu(track),
                        builder: (context, pressed) => Container(
                          decoration: BoxDecoration(
                            color: pressed || current ? c.accent.withValues(alpha: current ? 0.08 : 0.12) : Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 30,
                                child: Text((i + 1).toString().padLeft(2, '0'), style: Holo.mono(size: 12, color: color, weight: current ? FontWeight.w700 : FontWeight.w400)),
                              ),
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(named.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.text(size: 13.5, weight: FontWeight.w600, color: color)),
                                    Text(
                                      named.artist ?? track.playlist ?? album.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Holo.text(size: 11, color: current ? c.accent.withValues(alpha: 0.8) : c.dim),
                                    ),
                                  ],
                                ),
                              ),
                              if (favorites?.isFavorite(track.durationKey) ?? false) ...[HoloIcon(HoloGlyph.heartFull, size: 12, color: c.accent, glow: false), const SizedBox(width: 6)],
                              Text(duration == null || duration <= Duration.zero ? '--:--' : clock(duration), style: Holo.mono(size: 11, color: color)),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
