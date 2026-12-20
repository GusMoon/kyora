import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../widgets/two_finger_sweep.dart';
import '../../data/gesture_settings.dart';
import '../../data/audio_engine.dart' show RepeatKind;
import '../../data/favorites_store.dart';
import '../../data/music_store.dart' show TrackSaveException;
import '../../models/album_entry.dart';
import '../../models/track.dart';
import '../../state/local_music_controller.dart';
import '../../state/music_controller.dart';
import '../../state/player_controller.dart';
import '../../theme.dart';
import '../../util/format.dart';
import '../../util/picker.dart';
import '../album_options.dart' show AlbumDeletion, RateMeter;
import '../folder_settings.dart';
import '../holo/holo.dart';
import '../holo/holo_icons.dart';
import '../holo/holo_menu.dart';
import '../holo/holo_panel.dart';
import '../move_sheet.dart' show MoveTarget;
import '../music_actions.dart';
import '../server/file_navigator.dart' show confirmHolo;
import 'disc_ring.dart';

/// **Music**, en horizontal: a la **izquierda la ruleta de discos** (un anillo 3D con un disco por álbum; deslizar lo gira) y a la
/// **derecha un panel con pestañas**: las canciones del álbum de delante, las **favoritas** y las **enviadas** (las que llegaron del
/// servidor y las sueltas del teléfono, para moverlas a un álbum).
///
/// * El disco del álbum que suena **gira** y lleva por fuera el arco del avance. Tocar su centro pausa o reanuda (o pone el álbum, si es
///   otro); un toque en el **costado izquierdo** es la canción **anterior** y en el **derecho**, la **siguiente**. Mantenerlo abre sus
///   opciones.
/// * **Todo pasa dentro del panel derecho**, con las mismas filas de la lista: mantener una canción enseña sus opciones; «Mover a un
///   álbum», la lista de álbumes; mantener el disco, las del álbum. «‹» vuelve a las canciones.
/// * **Mover una enviada a un álbum** la baja a esa carpeta del teléfono y la borra del servidor.
/// * **Al entrar**, si no suena nada se pone el aleatorio entre todas las canciones (y si estaba en pausa, sigue), salvo que en Config se
///   apague.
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

/// Las pestañas del panel derecho.
enum MusicTab { album, favorites, received }

const _tabLabel = {MusicTab.album: 'Álbum', MusicTab.favorites: 'Favoritas', MusicTab.received: 'Enviadas'};

/// Lo que enseña el panel derecho en vez de las canciones: una lista de opciones (las de una canción o un álbum, a qué álbum moverla…) o
/// algo propio ([body]). «‹» la cierra ([onBack]).
class _Sheet {
  const _Sheet({required this.id, required this.title, this.subtitle, this.rows = const [], this.body, this.onBack});

  final String id;
  final String title;
  final String? subtitle;
  final List<_Option> rows;
  final WidgetBuilder? body;
  final VoidCallback? onBack;
}

class _Option {
  const _Option({required this.id, required this.label, this.glyph, this.leading, this.detail, this.danger = false, this.active = false, required this.onTap});

  final String id;
  final String label;
  final HoloGlyph? glyph;
  final Widget? leading;
  final String? detail;
  final bool danger;
  final bool active;
  final VoidCallback onTap;
}

class _MusicSectionState extends State<MusicSection> with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));
  StreamSubscription<String>? _notices;
  MusicTab _tab = MusicTab.album;
  /// Las canciones elegidas con dos dedos (o tocándolas mientras se elige): su clave, ver [_keyOf].
  final Set<String> _picked = {};
  int _front = 0;
  _Sheet? _sheet;

  /// Ya se miró si había que empezar a sonar (una vez por visita), y se están reuniendo las canciones para el aleatorio.
  bool _autoChecked = false;
  bool _preparing = false;

  @override
  void initState() {
    super.initState();
    _front = _initialFront();
    _notices = widget.controller.notices.listen((text) {
      if (mounted) holoToast(context, text);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_readFront());
    });
  }

  @override
  void dispose() {
    unawaited(_notices?.cancel());
    _spin.dispose();
    _sheet?.onBack?.call();
    super.dispose();
  }

  // ---------- los álbumes ----------

  /// Los álbumes: las carpetas de la carpeta elegida (las canciones sueltas de la raíz y las enviadas van en la pestaña «Enviadas»).
  List<AlbumEntry> _albums() {
    final local = widget.local;
    if (local == null || !local.hasFolder || (local.atRoot && local.error != null)) return const [];
    return [for (final folder in local.rootFolders) AlbumEntry(id: folder.uri, title: folder.name, folder: folder)];
  }

  /// El álbum de la canción que suena: la dirección de su carpeta, o `received` / `root` (las enviadas y las sueltas: no tienen disco).
  String? _albumOf(Track? track) {
    if (track == null) return null;
    if (!track.isLocal) return 'received';
    return widget.local?.albumIdOf(track);
  }

  int _initialFront() {
    final id = _albumOf(widget.player?.current);
    final at = _albums().indexWhere((a) => a.id == id);
    return at < 0 ? 0 : at;
  }

  AlbumEntry? get _frontAlbum {
    final albums = _albums();
    return albums.isEmpty ? null : albums[_front.clamp(0, albums.length - 1)];
  }

  /// Las canciones de un álbum, si ya se leyeron.
  List<Track>? _songs(AlbumEntry e) {
    final local = widget.local;
    if (local == null) return const [];
    return local.tracksIn(e.dirUri) ?? (local.currentUri == e.dirUri && !local.loading ? local.songs : null);
  }

  /// Pone al controlador en la carpeta del álbum para que la lea (si no se leyó ya por adelantado).
  Future<void> _read(AlbumEntry e) async {
    final local = widget.local;
    if (local == null || _songs(e) != null) return;
    if (!local.atRoot) await local.goTo(0);
    if (e.folder != null) await local.open(e.folder!);
  }

  ({String? file, String? url}) _coverOf(AlbumEntry e) => (file: widget.local?.albumArt(e.id), url: null);

  /// Las lecturas van en fila: al girar rápido no se pisan (cada una lee el álbum que esté delante cuando le toca).
  Future<void> _reading = Future.value();

  Future<void> _readFront() => _reading = _reading.then((_) async {
    if (!mounted) return;
    final album = _frontAlbum;
    if (album != null) await _read(album);
  }).catchError((Object _) {});

  void _onFront(int index) {
    setState(() {
      _front = index;
      if (_tab != MusicTab.album) _tab = MusicTab.album;
      _picked.clear();
    });
    unawaited(_readFront());
  }

  /// Las favoritas: las del teléfono ya leídas y las enviadas, marcadas con el corazón.
  List<Track> _favoriteSongs() {
    final favorites = widget.favorites;
    if (favorites == null) return const [];
    return [
      ...?widget.local?.knownTracks(),
      ...widget.controller.tracks,
    ].where((t) => favorites.isFavorite(t.durationKey)).toList();
  }

  /// Las enviadas: las que siguen en el servidor y las sueltas en la raíz del teléfono (para moverlas a un álbum).
  List<Track> _receivedSongs() => [...widget.controller.tracks, ...?widget.local?.tracksIn(null)];

  List<Track>? _tabSongs() => switch (_tab) {
    MusicTab.album => _frontAlbum == null ? const [] : _songs(_frontAlbum!),
    MusicTab.favorites => _favoriteSongs(),
    MusicTab.received => _receivedSongs(),
  };

  // ---------- sonar ----------

  /// Al entrar: si no suena nada, el aleatorio entre todas; si estaba en pausa, sigue (según «Reproducir al entrar»).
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

  /// El álbum entero, en aleatorio o en orden (según Config › Música).
  Future<void> _playAlbum(AlbumEntry e) async {
    final player = widget.player;
    if (player == null) return;
    await _read(e);
    final songs = _songs(e) ?? const <Track>[];
    if (!mounted) return;
    if (songs.isEmpty) return holoToast(context, 'Este álbum no tiene canciones.');
    if (widget.controller.settings.albumShuffle) return player.playAlbumShuffled(songs);
    if (player.shuffle) await player.toggleShuffle();
    await player.play(songs.first, songs);
  }

  /// Un toque en el disco de delante: los costados, anterior y siguiente; el centro, pausa o reanuda (o pone ese álbum si suena otro).
  void _tapDisc(DiscZone zone) {
    if (!GestureScope.read(context).isOn(Gesture.discTaps)) return;
    final player = widget.player;
    final album = _frontAlbum;
    if (player == null || album == null) return;
    unawaited(HapticFeedback.selectionClick());
    switch (zone) {
      case DiscZone.left when player.current != null:
        unawaited(player.previous());
      case DiscZone.right when player.current != null:
        unawaited(player.next());
      case _:
        if (_albumOf(player.current) == album.id) {
          unawaited(player.toggle());
        } else {
          unawaited(_playAlbum(album));
        }
    }
  }

  /// El disco gira mientras suena su álbum (y no con las animaciones apagadas).
  void _syncSpin(bool spin) {
    if (spin == _spin.isAnimating) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (spin && !_spin.isAnimating) {
        unawaited(_spin.repeat());
      } else if (!spin && _spin.isAnimating) {
        _spin.stop();
      }
    });
  }

  // ---------- el panel: opciones, mover, álbumes ----------

  void _show(_Sheet sheet) {
    final old = _sheet;
    setState(() => _sheet = sheet);
    if (old != null && old.id != sheet.id) old.onBack?.call();
  }

  void _closeSheet() {
    final old = _sheet;
    if (old == null) return;
    setState(() => _sheet = null);
    old.onBack?.call();
  }

  /// Una pregunta con varias respuestas, dentro del panel. `null` si se vuelve atrás.
  Future<T?> _choose<T>({required String id, required String title, String? subtitle, required List<(T, String, HoloGlyph, bool)> options}) {
    final done = Completer<T?>();
    _show(
      _Sheet(
        id: id,
        title: title,
        subtitle: subtitle,
        onBack: () {
          if (!done.isCompleted) done.complete(null);
        },
        rows: [
          for (final (i, (value, label, glyph, danger)) in options.indexed)
            _Option(
              id: 'choice-$i',
              label: label,
              glyph: glyph,
              danger: danger,
              onTap: () {
                if (!done.isCompleted) done.complete(value);
                setState(() => _sheet = null);
              },
            ),
        ],
      ),
    );
    return done.future;
  }

  MusicActions? _actions() {
    final local = widget.local;
    if (local == null) return null;
    return MusicActions(local: local, player: widget.player, dialogs: _PanelDialogs(this));
  }

  /// Las opciones de una canción.
  void _songOptions(Track track) {
    unawaited(HapticFeedback.selectionClick());
    final favorites = widget.favorites;
    final favorite = favorites?.isFavorite(track.durationKey) ?? false;
    final named = splitArtistTitle(track.title);
    final local = track.isLocal && widget.local != null;
    final list = _tabSongs() ?? [track];
    _show(
      _Sheet(
        id: 'song',
        title: named.title,
        subtitle: named.artist ?? (track.isLocal ? 'En el teléfono' : 'En el servidor'),
        rows: [
          _Option(id: 'play', label: 'Poner ahora', glyph: HoloGlyph.play, onTap: () {
            _closeSheet();
            unawaited(widget.player?.play(track, list));
          }),
          if (favorites != null)
            _Option(id: 'fav', label: favorite ? 'Quitar de favoritas' : 'Favorita', glyph: favorite ? HoloGlyph.heartFull : HoloGlyph.heart, onTap: () {
              _closeSheet();
              unawaited(favorites.toggle(track.durationKey));
            }),
          _Option(id: 'move', label: 'Mover a un álbum', glyph: HoloGlyph.folder, detail: track.isLocal ? null : 'se borra del servidor', onTap: () => _moveOptions(track)),
          if (local) ...[
            _Option(id: 'rename', label: 'Cambiar el nombre', glyph: HoloGlyph.edit, onTap: () {
              _closeSheet();
              unawaited(_actions()?.renameTrack(track));
            }),
            _Option(id: 'delete', label: 'Borrar del teléfono', glyph: HoloGlyph.trash, danger: true, onTap: () {
              _closeSheet();
              unawaited(_actions()?.deleteTrack(track, title: named.title));
            }),
          ],
        ],
      ),
    );
  }

  /// A qué álbum moverla: la lista de álbumes, dentro del panel.
  void _moveOptions(Track track) => _moveSheet([track], subtitle: splitArtistTitle(track.title).title, here: track.isLocal ? _albumOf(track) : null);

  /// La lista de álbumes para mover estas canciones (en el panel). `here`: el álbum en el que ya están, que no sale.
  void _moveSheet(List<Track> tracks, {String? subtitle, String? here}) {
    final local = widget.local;
    if (local == null || !local.hasFolder) {
      _show(
        _Sheet(
          id: 'move',
          title: 'Mover a…',
          subtitle: subtitle,
          rows: [
            _Option(id: 'folder', label: 'Elegir la carpeta de tu música', glyph: HoloGlyph.folder, onTap: () {
              _closeSheet();
              unawaited(showFolderSettings(context, widget.controller));
            }),
          ],
        ),
      );
      return;
    }
    _show(
      _Sheet(
        id: 'move',
        title: 'Mover a…',
        subtitle: subtitle ?? '${tracks.length} canciones',
        rows: [
          for (final folder in local.rootFolders)
            if (folder.uri != here)
              _Option(
                id: folder.uri,
                label: folder.name,
                leading: _AlbumThumb(file: local.albumArt(folder.uri)),
                detail: _count(local.tracksIn(folder.uri)?.length ?? folder.count),
                onTap: () => unawaited(_moveAll(tracks, folder)),
              ),
          _Option(id: 'new', label: 'Nuevo álbum', glyph: HoloGlyph.plus, onTap: () => unawaited(_moveToNew(tracks))),
        ],
      ),
    );
  }

  static String _count(int n) => n == 1 ? '1 canción' : '$n canciones';

  Future<void> _moveToNew(List<Track> tracks) async {
    final local = widget.local;
    if (local == null) return;
    final name = await askHoloText(context, title: 'Nuevo álbum', hint: 'Nombre del álbum', confirm: 'Crear');
    if (name == null || !mounted) return;
    try {
      final folder = await local.createFolder(name, parentGiven: true);
      if (mounted) await _moveAll(tracks, folder);
    } on TrackSaveException catch (e) {
      if (mounted) holoToast(context, e.message);
    }
  }

  /// Mueve estas canciones a un álbum: las del teléfono se llevan de carpeta; las enviadas se guardan allí y se borran del servidor.
  Future<void> _moveAll(List<Track> tracks, LocalFolder folder) async {
    final local = widget.local;
    if (local == null || tracks.isEmpty) return;
    _closeSheet();
    final mine = [for (final t in tracks) if (t.isLocal) t];
    final server = [for (final t in tracks) if (!t.isLocal) t];
    var moved = 0;
    final messages = <String>[];
    if (mine.isNotEmpty) {
      for (final t in mine) {
        await _actions()?.stopIfQueued(t);
      }
      try {
        final result = await local.move(mine, toUri: folder.uri);
        moved += result.moved;
        if (result.failures.isNotEmpty) messages.add('No se pudo mover ${result.failures.length}: ${result.failures.values.first}');
      } on TrackSaveException catch (e) {
        messages.add(e.message);
      }
    }
    for (final t in server) {
      final message = await widget.controller.moveToAlbum(t, folder);
      if (message.startsWith('Movida')) moved++;
      messages.add(message);
    }
    if (server.isNotEmpty) await local.afterExternalSave(folder.uri);
    if (!mounted) return;
    setState(() => _picked.clear());
    if (tracks.length == 1 && messages.length == 1) {
      holoToast(context, messages.single);
    } else if (messages.isEmpty) {
      holoToast(context, 'Se movieron $moved de ${tracks.length} a «${folder.name}».');
    } else {
      holoToast(context, 'Se movieron $moved de ${tracks.length} a «${folder.name}». ${messages.first}');
    }
  }

  /// Las opciones de un álbum (mantener su disco o «⋯»).
  void _albumOptions(AlbumEntry e) {
    unawaited(HapticFeedback.selectionClick());
    final songs = _songs(e) ?? const <Track>[];
    final player = widget.player;
    final local = widget.local;
    void run(Future<void> Function() action) {
      _closeSheet();
      unawaited(action());
    }

    _show(
      _Sheet(
        id: 'album',
        title: e.title,
        subtitle: songs.isEmpty ? null : _count(songs.length),
        rows: [
          if (songs.isNotEmpty && player != null) _Option(id: 'shuffle', label: 'Aleatorio de este álbum', glyph: HoloGlyph.shuffle, onTap: () => run(() => player.playAlbumShuffled(songs))),
          _Option(id: 'all', label: 'Aleatorio de todo', glyph: HoloGlyph.shuffle, onTap: () => run(_shuffleAll)),
          if (player != null)
            _Option(
              id: 'repeat',
              label: 'Repetir',
              glyph: HoloGlyph.repeat,
              active: player.repeat != RepeatKind.off,
              detail: switch (player.repeat) {
                RepeatKind.off => 'no',
                RepeatKind.all => 'toda la cola',
                RepeatKind.one => 'esta canción',
              },
              onTap: () {
                unawaited(player.cycleRepeat().then((_) {
                  if (mounted && _sheet?.id == 'album') _albumOptions(e);
                }));
              },
            ),
          if (player != null) _Option(id: 'speed', label: 'Velocidad y tono', glyph: HoloGlyph.speed, onTap: _speedOptions),
          if (local != null) _Option(id: 'cover', label: 'Cambiar la portada', glyph: HoloGlyph.image, onTap: () => _coverOptions(e)),
          _Option(id: 'rename', label: 'Cambiar el nombre', glyph: HoloGlyph.edit, onTap: () => run(() async => _actions()?.renameAlbum(e))),
          if (local?.hasFolder ?? false) _Option(id: 'new', label: 'Nuevo álbum', glyph: HoloGlyph.plus, onTap: () => run(() async => _actions()?.newAlbum())),
          _Option(id: 'folder', label: 'Carpeta de la música', glyph: HoloGlyph.folder, onTap: () => run(() => showFolderSettings(context, widget.controller))),
          _Option(id: 'refresh', label: 'Volver a leer', glyph: HoloGlyph.refresh, onTap: () => run(() => Future.wait([widget.controller.refresh(), ?local?.refresh()]))),
          _Option(id: 'delete', label: 'Borrar el álbum', glyph: HoloGlyph.trash, danger: true, onTap: () => run(() async => _actions()?.deleteAlbum(e))),
        ],
      ),
    );
  }

  void _coverOptions(AlbumEntry e) {
    final local = widget.local;
    if (local == null) return;
    final has = local.albumCoverOf(e.id) != null;
    Future<void> guard(Future<void> Function() action) async {
      _closeSheet();
      try {
        await action();
      } on TrackSaveException catch (error) {
        if (mounted) holoToast(context, error.message);
      }
    }

    _show(
      _Sheet(
        id: 'cover',
        title: 'Portada',
        subtitle: e.title,
        rows: [
          _Option(id: 'pick', label: has ? 'Cambiar portada' : 'Poner portada', glyph: HoloGlyph.image, onTap: () => unawaited(guard(() async {
            final path = await widget.pickCover();
            if (path != null) await local.setAlbumCover(e.id, path);
          }))),
          if (has) _Option(id: 'clear', label: 'Quitar portada', glyph: HoloGlyph.close, onTap: () => unawaited(guard(() => local.clearAlbumCover(e.id)))),
        ],
      ),
    );
  }

  /// La velocidad y el tono de lo que suena, cada uno con su deslizador (de 0,5× a 1,5×), dentro del panel.
  void _speedOptions() {
    final player = widget.player;
    if (player == null) return;
    _show(
      _Sheet(
        id: 'speed',
        title: 'Velocidad y tono',
        body: (context) => ListenableBuilder(
          key: const Key('music-speed'),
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
            return ListView(
              padding: const EdgeInsets.fromLTRB(4, 8, 12, 4),
              children: [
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
        if (albums.isNotEmpty && _front >= albums.length) _front = albums.length - 1;
        final player = widget.player;
        final playingAlbum = _albumOf(player?.current);
        final frontAlbum = _frontAlbum;
        final spinning = player != null && player.playing && frontAlbum != null && playingAlbum == frontAlbum.id && !MediaQuery.disableAnimationsOf(context);
        _syncSpin(spinning);
        return Row(
          key: const Key('music-section'),
          children: [
            Expanded(flex: 11, child: _left(context, albums, playingAlbum)),
            const SizedBox(width: 6),
            Expanded(
              flex: 10,
              child: Padding(padding: const EdgeInsets.fromLTRB(0, 6, 14, 6), child: _panel(context)),
            ),
          ],
        );
      },
    );
  }

  // ---------- la izquierda: los discos ----------

  Widget _left(BuildContext context, List<AlbumEntry> albums, String? playingAlbum) {
    final c = context.colors;
    final local = widget.local;
    final player = widget.player;
    final noFolder = local != null && !local.hasFolder;
    final broken = local != null && local.atRoot && local.error != null;
    if (noFolder || broken || albums.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            HoloDisc(size: 120),
            const SizedBox(height: 14),
            if (noFolder || broken)
              HoloTextButton(
                key: const Key('music-choose-folder'),
                label: noFolder ? 'Elegir la carpeta de tu música' : (local.error ?? 'Reintentar'),
                glyph: HoloGlyph.folder,
                onTap: () => unawaited(noFolder || local.folderLost ? showFolderSettings(context, widget.controller) : local.refresh()),
              )
            else
              Text(local == null || local.loading ? 'LEYENDO…' : 'SIN ÁLBUMES - MANTÉN UNA CANCIÓN PARA CREAR UNO', style: Holo.label(size: 10, color: c.dim, glow: false)),
          ],
        ),
      );
    }
    final front = albums[_front.clamp(0, albums.length - 1)];
    final current = player?.current;
    final named = current == null ? null : splitArtistTitle(current.title);
    final frontPlays = playingAlbum == front.id;
    return Column(
      children: [
        Expanded(
          child: RepaintBoundary(
            child: DiscRing(
              count: albums.length,
              front: _front.clamp(0, albums.length - 1),
              speed: widget.controller.settings.deckSpeed,
              onFront: _onFront,
              onTapFront: _tapDisc,
              onLongPressFront: () => _albumOptions(front),
              discBuilder: (context, i, size, isFront) {
                final album = albums[i];
                final cover = _coverOf(album);
                final plays = playingAlbum == album.id;
                return HoloDisc(
                  key: Key('album-${album.id}'),
                  size: size,
                  file: cover.file,
                  url: cover.url,
                  playing: plays,
                  spin: isFront && plays ? _spin : null,
                  position: isFront && plays ? player?.positionListenable : null,
                  total: player?.duration ?? Duration.zero,
                );
              },
            ),
          ),
        ),
        // debajo del disco: el álbum y, si es el que suena, la canción y el tiempo
        SizedBox(
          height: 40,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                front.title.toUpperCase(),
                key: const Key('music-front-title'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Holo.label(size: 11, color: frontPlays ? c.accent : c.ink),
              ),
              const SizedBox(height: 2),
              if (frontPlays && named != null && player != null)
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(named.title, key: const Key('music-title'), maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.text(size: 12, weight: FontWeight.w600, color: c.ink)),
                    ),
                    const SizedBox(width: 8),
                    ValueListenableBuilder<Duration>(
                      valueListenable: player.positionListenable,
                      builder: (context, at, _) => Text('${clock(at)} / ${clock(player.duration)}', key: const Key('music-time'), style: Holo.mono(size: 10.5, color: c.dim)),
                    ),
                  ],
                )
              else
                Text(
                  _preparing ? 'PREPARANDO…' : 'TOCA EL DISCO PARA PONERLO',
                  style: Holo.label(size: 8.5, color: c.dim, spacing: 1.2, glow: false),
                ),
            ],
          ),
        ),
      ],
    );
  }

  // ---------- la derecha: el panel ----------

  Widget _panel(BuildContext context) {
    final sheet = _sheet;
    return HoloPanel(
      key: const Key('music-playlist'),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 4),
      radius: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: sheet == null ? _songsView(context) : _sheetView(context, sheet),
      ),
    );
  }

  Widget _tabs(BuildContext context) {
    final c = context.colors;
    String? count(MusicTab tab) => switch (tab) {
      MusicTab.album => null,
      MusicTab.favorites => _favoriteSongs().isEmpty ? null : '${_favoriteSongs().length}',
      MusicTab.received => _receivedSongs().isEmpty ? null : '${_receivedSongs().length}',
    };
    return Container(
      height: 30,
      margin: const EdgeInsets.only(right: 8),
      decoration: BoxDecoration(border: Border.all(color: c.accent.withValues(alpha: 0.5)), borderRadius: BorderRadius.circular(8)),
      child: Row(
        children: [
          for (final tab in MusicTab.values)
            Expanded(
              child: GestureDetector(
                key: Key('music-tab-${tab.name}'),
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() {
                  _tab = tab;
                  _picked.clear();
                }),
                child: AnimatedContainer(
                  duration: Holo.fast,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: tab == _tab ? c.accent.withValues(alpha: 0.85) : Colors.transparent, borderRadius: BorderRadius.circular(7)),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(_tabLabel[tab]!.toUpperCase(), style: Holo.label(size: 9.5, spacing: 1.2, color: tab == _tab ? Holo.deep : c.ink, glow: false)),
                        ),
                      ),
                      if (count(tab) != null) ...[
                        const SizedBox(width: 6),
                        Text(count(tab)!, style: Holo.mono(size: 10, color: tab == _tab ? Holo.deep : c.accent, weight: FontWeight.w700)),
                      ],
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _songsView(BuildContext context) {
    final c = context.colors;
    final album = _frontAlbum;
    final list = _tabSongs();
    final player = widget.player;
    final local = widget.local;
    final title = switch (_tab) {
      MusicTab.album => album?.title ?? 'Sin álbumes',
      MusicTab.favorites => 'Favoritas',
      MusicTab.received => 'Enviadas',
    };
    final empty = switch (_tab) {
      MusicTab.album => album == null ? 'Crea un álbum para guardar tus canciones.' : 'Este álbum no tiene canciones.',
      MusicTab.favorites => 'Aún no tienes favoritas: mantén una canción.',
      MusicTab.received => 'No hay canciones nuevas.',
    };
    return [
      _tabs(context),
      const SizedBox(height: 4),
      if (_picked.isNotEmpty)
        _pickBar(context)
      else
        Row(
          children: [
            Expanded(
              child: Text(title.toUpperCase(), key: const Key('music-playlist-title'), maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.label(size: 10.5, color: c.ink, glow: false)),
            ),
            if (list != null && list.isNotEmpty) Text(_count(list.length).toUpperCase(), style: Holo.label(size: 8.5, color: c.dim, spacing: 1.2, glow: false)),
            if (_tab == MusicTab.album && album != null)
              HoloIconButton(key: const Key('music-album-menu'), size: 30, icon: HoloIcon(HoloGlyph.more, size: 15, color: c.ink), onTap: () => _albumOptions(album), tooltip: 'Opciones del álbum')
            else if (_tab == MusicTab.favorites && list != null && list.isNotEmpty)
              HoloIconButton(key: const Key('music-favorites-menu'), size: 30, icon: HoloIcon(HoloGlyph.more, size: 15, color: c.ink), onTap: _favoritesOptions, tooltip: 'Opciones de favoritas')
            else
              const SizedBox(height: 30, width: 8),
          ],
        ),
      const HoloLine(glow: false),
      Expanded(
        child: list == null
            ? Center(child: Text('LEYENDO…', style: Holo.label(size: 10, color: c.dim)))
            : list.isEmpty
            ? Center(child: Text(empty, textAlign: TextAlign.center, style: Holo.text(size: 13, color: c.dim)))
            : TwoFingerSweep(
                enabled: GestureScope.of(context).isOn(Gesture.musicMultiSelect),
                onSweep: (i) => _sweepPick(list[i]),
                child: ListView.builder(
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
                  final favorite = widget.favorites?.isFavorite(track.durationKey) ?? false;
                  final picked = _picked.contains(_keyOf(track));
                  return SweepRow(
                    index: i,
                    child: _Row(
                    key: Key('song-$i'),
                    active: current || picked,
                    leading: _tab == MusicTab.album
                        ? Text((i + 1).toString().padLeft(2, '0'), style: Holo.mono(size: 12, color: color, weight: current ? FontWeight.w700 : FontWeight.w400))
                        : HoloIcon(track.isLocal ? HoloGlyph.phone : HoloGlyph.server, key: Key('song-source-$i'), size: 15, color: current ? c.accent : c.dim, glow: false),
                    title: named.title,
                    subtitle: named.artist ?? track.playlist ?? (track.isLocal ? (_tab == MusicTab.received ? 'Suelta en el teléfono' : title) : 'En el servidor'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (favorite) ...[HoloIcon(HoloGlyph.heartFull, size: 12, color: c.accent, glow: false), const SizedBox(width: 6)],
                        if (widget.controller.stateOf(track) == TrackState.saving)
                          Text('GUARDANDO', style: Holo.label(size: 8, color: c.accent, glow: false))
                        else
                          Text(duration == null || duration <= Duration.zero ? '--:--' : clock(duration), style: Holo.mono(size: 11, color: color)),
                      ],
                    ),
                    onTap: _picked.isNotEmpty ? () => _togglePick(track) : () => unawaited(player?.play(track, list)),
                    onLongPress: GestureScope.of(context).isOn(Gesture.songHold) ? () => _songOptions(track) : null,
                  ),
                  );
                },
              ),
              ),
      ),
    ];
  }

  /// La clave de una canción en la selección (la de su archivo, o la de su servidor).
  static String _keyOf(Track track) => track.localUri ?? track.id;

  void _togglePick(Track track) {
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      final key = _keyOf(track);
      if (!_picked.remove(key)) _picked.add(key);
    });
  }

  /// Lo que pasan los dos dedos: se elige (sin quitar nada, para barrer varias seguidas).
  void _sweepPick(Track track) {
    final key = _keyOf(track);
    if (_picked.contains(key)) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() => _picked.add(key));
  }

  /// Las canciones elegidas, en el orden en que se ven.
  List<Track> _pickedTracks() => [for (final t in _tabSongs() ?? const <Track>[]) if (_picked.contains(_keyOf(t))) t];

  Widget _pickBar(BuildContext context) {
    final c = context.colors;
    final picked = _pickedTracks();
    final local = widget.local;
    final mine = [for (final t in picked) if (t.isLocal) t];
    return Row(
      key: const Key('music-pick-bar'),
      children: [
        Expanded(
          child: Text('${picked.length} ELEGIDAS', key: const Key('music-pick-count'), maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.label(size: 10.5, color: c.accent)),
        ),
        HoloIconButton(
          key: const Key('music-pick-move'),
          size: 30,
          icon: HoloIcon(HoloGlyph.folder, size: 15, color: c.ink),
          onTap: picked.isEmpty ? () {} : () => _moveSheet(picked, here: null),
          tooltip: 'Mover las elegidas',
        ),
        if (local != null)
          HoloIconButton(
            key: const Key('music-pick-delete'),
            size: 30,
            icon: HoloIcon(HoloGlyph.trash, size: 15, color: c.warn),
            onTap: mine.isEmpty ? () {} : () => unawaited(_deletePicked(mine)),
            tooltip: 'Borrar del teléfono',
          ),
        HoloIconButton(key: const Key('music-pick-cancel'), size: 30, icon: HoloIcon(HoloGlyph.close, size: 15, color: c.ink), onTap: () => setState(_picked.clear), tooltip: 'Dejar de elegir'),
      ],
    );
  }

  /// Borra del teléfono las elegidas (las del servidor no se borran desde aquí).
  Future<void> _deletePicked(List<Track> mine) async {
    final local = widget.local;
    if (local == null) return;
    final sure = await confirmHolo(context, title: '¿Borrar ${mine.length == 1 ? 'la canción' : '${mine.length} canciones'}?', subtitle: 'Se quitan del teléfono. No se puede deshacer.');
    if (!sure || !mounted) return;
    for (final t in mine) {
      await _actions()?.stopIfQueued(t);
    }
    final result = await local.delete(mine);
    if (!mounted) return;
    setState(() => _picked.clear());
    holoToast(context, result.failures.isEmpty ? 'Borradas del teléfono.' : 'No se pudieron borrar ${result.failures.length}.');
  }

  void _favoritesOptions() {
    unawaited(HapticFeedback.selectionClick());
    final songs = _favoriteSongs();
    _show(
      _Sheet(
        id: 'favorites',
        title: 'Favoritas',
        subtitle: _count(songs.length),
        rows: [
          _Option(id: 'move-all', label: 'Mover todas a un álbum', glyph: HoloGlyph.folder, onTap: () => _moveSheet(songs, subtitle: 'Favoritas · ${_count(songs.length)}')),
        ],
      ),
    );
  }

  List<Widget> _sheetView(BuildContext context, _Sheet sheet) {
    final c = context.colors;
    return [
      Row(
        key: Key('music-sheet-${sheet.id}'),
        children: [
          HoloIconButton(key: const Key('music-sheet-back'), size: 32, icon: HoloIcon(HoloGlyph.back, size: 14, color: c.ink), onTap: _closeSheet, tooltip: 'Volver'),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(sheet.title.toUpperCase(), key: const Key('music-sheet-title'), maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.label(size: 10.5, color: c.ink, glow: false)),
                if (sheet.subtitle != null) Text(sheet.subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.text(size: 11, color: c.dim)),
              ],
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      const SizedBox(height: 4),
      const HoloLine(glow: false),
      Expanded(
        child: sheet.body != null
            ? sheet.body!(context)
            : ListView.builder(
                key: const Key('music-options'),
                padding: const EdgeInsets.only(right: 8, top: 2),
                itemCount: sheet.rows.length,
                itemExtent: 44,
                itemBuilder: (context, i) {
                  final o = sheet.rows[i];
                  final color = o.danger ? c.warn : (o.active ? c.accent : c.ink);
                  return _Row(
                    key: Key('music-option-${o.id}'),
                    active: o.active,
                    leading: o.leading ?? (o.glyph == null ? null : HoloIcon(o.glyph!, size: 16, color: color, glow: false)),
                    title: o.label,
                    titleColor: o.danger ? c.warn : null,
                    trailing: o.detail == null ? null : Text(o.detail!, style: Holo.mono(size: 10.5, color: c.dim)),
                    onTap: o.onTap,
                  );
                },
              ),
      ),
    ];
  }
}

/// Una fila del panel derecho: la misma para las canciones, las opciones y los álbumes de destino (un dibujo o número a la izquierda,
/// el título, una línea debajo y un dato a la derecha). Tocarla la usa; mantenerla abre sus opciones.
class _Row extends StatelessWidget {
  const _Row({super.key, required this.title, this.subtitle, this.leading, this.trailing, this.active = false, this.titleColor, this.onTap, this.onLongPress});

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final bool active;
  final Color? titleColor;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = titleColor ?? (active ? c.accent : c.ink);
    return HoloTap(
      onTap: onTap,
      onLongPress: onLongPress,
      builder: (context, pressed) => Container(
        decoration: BoxDecoration(
          color: pressed || active ? c.accent.withValues(alpha: active ? 0.08 : 0.12) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Row(
          children: [
            SizedBox(width: 30, child: Align(alignment: Alignment.centerLeft, child: leading)),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.text(size: 13.5, weight: FontWeight.w600, color: color)),
                  if (subtitle != null)
                    Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.text(size: 11, color: active ? c.accent.withValues(alpha: 0.8) : c.dim)),
                ],
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

/// La portada pequeña y redonda de un álbum (en la lista de destinos al mover).
class _AlbumThumb extends StatelessWidget {
  const _AlbumThumb({this.file});

  final String? file;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final placeholder = DecoratedBox(
      decoration: BoxDecoration(color: c.accent.withValues(alpha: 0.12)),
      child: Center(child: HoloIcon(HoloGlyph.music, size: 12, color: c.accent, glow: false)),
    );
    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: c.accent.withValues(alpha: 0.6))),
      clipBehavior: Clip.antiAlias,
      child: file == null ? placeholder : Image.file(File(file!), fit: BoxFit.cover, cacheWidth: 72, errorBuilder: (_, _, _) => placeholder),
    );
  }
}

/// Las preguntas de las acciones de música, dentro del panel derecho: elegir entre opciones y el álbum de destino van en sus filas; los
/// nombres y las confirmaciones, en los cuadros pequeños del holograma.
class _PanelDialogs implements MusicDialogs {
  _PanelDialogs(this._s);

  final _MusicSectionState _s;

  BuildContext get _context => _s.context;

  @override
  bool get alive => _s.mounted;

  @override
  Future<String?> askName({required String title, required String hint, required String confirm, String initial = ''}) =>
      askHoloText(_context, title: title, hint: hint, initial: initial, confirm: confirm);

  @override
  Future<bool> confirmDeleteSongs({required String title, required int count}) =>
      confirmHolo(_context, title: '¿Borrar ${_MusicSectionState._count(count)} de «$title»?', subtitle: 'Se borran del teléfono; no se puede deshacer.');

  @override
  Future<bool> confirmDeleteSong({required String title}) =>
      confirmHolo(_context, title: '¿Borrar «$title» del teléfono?', subtitle: 'Se borra el archivo; no se puede deshacer.');

  @override
  Future<bool> confirmDeleteEmptyAlbum({required String title}) => confirmHolo(_context, title: '¿Borrar el álbum «$title»?', subtitle: 'Está vacío.');

  @override
  Future<AlbumDeletion?> askDeleteAlbum({required String title, required int count}) => _s._choose<AlbumDeletion>(
    id: 'album-delete',
    title: 'Borrar «$title»',
    subtitle: 'Tiene ${_MusicSectionState._count(count)}: pásalas a otro álbum o se borran con él.',
    options: const [
      (AlbumDeletion.moveFirst, 'Pasarlas a otro álbum', HoloGlyph.folder, false),
      (AlbumDeletion.deleteAll, 'Borrar todo', HoloGlyph.trash, true),
    ],
  );

  @override
  Future<MoveTarget?> pickMoveTarget(LocalMusicController local, {required int count}) {
    final here = local.currentUri;
    return _s._choose<MoveTarget>(
      id: 'move',
      title: 'Mover a…',
      subtitle: _MusicSectionState._count(count),
      options: [
        for (final folder in local.rootFolders)
          if (folder.uri != here) (MoveTarget(uri: folder.uri, name: folder.name), folder.name, HoloGlyph.folder, false),
      ],
    );
  }

  @override
  void notify(String text) {
    if (_s.mounted) holoToast(_context, text);
  }
}
