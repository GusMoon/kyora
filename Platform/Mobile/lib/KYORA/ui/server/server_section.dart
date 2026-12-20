import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/account_backend.dart';
import '../../data/chat_backend.dart';
import '../../data/cloud_files.dart';
import '../../data/server_stats.dart';
import '../../data/vault_source.dart';
import '../../state/chat_controller.dart';
import '../../state/cloud_controller.dart';
import '../../state/player_controller.dart';
import '../../state/server_controller.dart';
import '../../state/system_controller.dart';
import '../../state/vault_controller.dart';
import '../../theme.dart';
import '../../util/format.dart';
import '../../util/picker.dart';
import '../holo/holo.dart';
import '../holo/holo_floor.dart';
import '../holo/holo_icons.dart';
import '../holo/holo_menu.dart';
import '../holo/holo_panel.dart';
import '../image_viewer.dart';
import '../vault_actions.dart';
import '../vault_viewers.dart';
import '../widgets/app_backdrop.dart';
import 'file_navigator.dart';
import 'file_stage.dart';
import 'server_model.dart';

/// Abre una dirección con la app que toque (el navegador, un visor de PDF…). `true` si alguien la abrió.
typedef UrlOpener = Future<bool> Function(String url);

Future<bool> _launch(String url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

/// Elige archivos del teléfono para mandarlos (la galería, la cámara, cualquier archivo).
typedef FilePick = Future<List<OutgoingFile>> Function(PickSource source);

/// Baja un archivo del servidor (para leer un texto o pintar un PDF en el centro).
typedef UrlFetch = Future<Uint8List> Function(String url);

Future<Uint8List> _fetch(String url) async {
  final response = await http.get(Uri.parse(url));
  if (response.statusCode != 200) throw const VaultException('No se pudo bajar el archivo del servidor.');
  return response.bodyBytes;
}

/// Las partes del servidor que se ven como carpetas: **Servidor** (todos los archivos que pasan entre el móvil y la PC, subas desde donde
/// subas; cada uno dice de dónde vino) y la música enviada.
enum CloudRoot { server, music }

const cloudRootLabel = {CloudRoot.server: 'Servidor', CloudRoot.music: 'Música'};

CloudRoot rootOf(CloudFile f) => switch (f.source) {
  CloudSource.chat => CloudRoot.server,
  CloudSource.music => CloudRoot.music,
};

/// El módulo del servidor donde cae cada tipo de archivo (Documentos se lleva también «otros»), y al revés.
ServerModule moduleOf(CloudKind kind) => switch (kind) {
  CloudKind.image => ServerModule.images,
  CloudKind.audio => ServerModule.audio,
  CloudKind.video => ServerModule.video,
  CloudKind.doc || CloudKind.other => ServerModule.docs,
};

/// Lo que guarda cada módulo del servidor (cuántos, cuánto y qué parte del total).
Map<ServerModule, ModuleStats> moduleStats(List<CloudFile> files) {
  final total = files.fold<int>(0, (n, f) => n + f.size);
  final out = <ServerModule, ModuleStats>{};
  for (final m in ServerModule.values) {
    final mine = [for (final f in files) if (moduleOf(f.kind) == m) f];
    final bytes = mine.fold<int>(0, (n, f) => n + f.size);
    out[m] = (count: mine.length, bytes: bytes, share: total <= 0 ? 0.0 : bytes / total);
  }
  return out;
}

/// **Archivos** y **Servidor**: los archivos del teléfono (**Local**) o los del servidor, con el navegador de tres partes ([FileNavigator]):
///
/// * **A la izquierda**, justo debajo de la marca, el rótulo **LOCAL** (o **SERVIDOR**): tocarlo cambia a los archivos del otro lado. Debajo,
///   las carpetas principales con forma de carpeta: el almacenamiento interno, la tarjeta y las **favoritas** (en el servidor: Servidor y
///   Música). Dentro de una carpeta, a la izquierda quedan ella y las de su mismo nivel, y arriba la de antes para volver.
/// * **A la derecha**, la lista de lo que hay en la carpeta elegida.
/// * **En el centro**, despejado, el modelo del holograma (el teléfono o el servidor) girando. Tocar un archivo lo enseña ahí: imágenes, PDF,
///   textos (.txt, .md…), vídeos y audios. **Mantenerlo** enseña su información y sus acciones (compartir, subir, nombre, bajar, borrar…).
///
/// La ficha «Archivos» del inicio empieza en Local ([focus]) y la ficha «Servidor», en el servidor. «Atrás» cierra lo del centro, después sube
/// de carpeta y, en la raíz, sale de la sección.
class ServerSection extends StatefulWidget {
  const ServerSection({
    super.key,
    required this.account,
    this.vault,
    this.cloud,
    this.server,
    this.chat,
    this.player,
    this.system,
    this.onSignIn,
    this.focus = ServerFocus.local,
    this.openUrl = _launch,
    this.pick = pickOutgoing,
    this.fetch = _fetch,
    this.media = realMedia,
  });

  final AccountBackend account;
  final VaultController? vault;
  final CloudController? cloud;
  final ServerController? server;

  /// La conversación con la PC: para enviarle archivos (lo pendiente sale solo al volver la conexión).
  final ChatController? chat;
  final PlayerController? player;
  final SystemController? system;
  final VoidCallback? onSignIn;

  /// El lado con el que se abre: los archivos del teléfono o los del servidor.
  final ServerFocus focus;
  final UrlOpener openUrl;
  final FilePick pick;
  final UrlFetch fetch;
  final MediaFactory media;

  @override
  State<ServerSection> createState() => _ServerSectionState();
}

/// Lo que abre una ficha del inicio: los archivos del teléfono o los del servidor.
enum ServerFocus { local, cloud }

/// Lo que se ve en el centro: un archivo (o carpeta) del teléfono o del servidor, en vista o su información. Lo que hay que leer se pide
/// una vez, al elegirlo (la sección se vuelve a pintar a menudo).
class _Staged {
  _Staged({required this.id, required this.info, this.local, this.remote, this.kind});

  final String id;
  final bool info;
  final VaultEntry? local;
  final CloudFile? remote;

  /// Una carpeta de tipo del servidor (su información).
  final CloudKind? kind;

  Future<Uint8List>? bytes;
  Future<String>? text;
  Future<String?>? url;
  Future<String>? path;
}

class _ServerSectionState extends State<ServerSection> with WidgetsBindingObserver, TickerProviderStateMixin {
  late bool _cloudSide = widget.focus == ServerFocus.cloud;

  /// El giro del modelo del centro (una vuelta cada [spinPeriod]); quieto con las animaciones apagadas.
  late final AnimationController _spin = AnimationController(vsync: this, duration: spinPeriod);

  static const spinPeriod = Duration(seconds: 40);
  CloudRoot _root = CloudRoot.server;
  CloudKind? _kind;
  _Staged? _staged;
  StreamSubscription<String>? _chatNotices;
  bool _hadPending = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations) unawaited(_spin.repeat());
    _refreshCloud();
    final vault = widget.vault;
    if (vault != null) {
      if (vault.view == VaultView.tree) unawaited(vault.setView(VaultView.grid));
      if (vault.root != null) unawaited(vault.refresh());
      unawaited(vault.checkAccess());
    }
    _chatNotices = widget.chat?.notices.listen((text) {
      if (mounted) holoToast(context, text);
    });
    widget.chat?.addListener(_onChat);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _spin.dispose();
    unawaited(_chatNotices?.cancel());
    widget.chat?.removeListener(_onChat);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshCloud();
      unawaited(widget.vault?.checkAccess()); // pudo darse el permiso en Ajustes
    }
  }

  /// Al terminar de enviar a la PC, la lista del servidor se vuelve a leer (ya están ahí).
  void _onChat() {
    final pending = widget.chat?.hasPending ?? false;
    if (_hadPending && !pending) _refreshCloud();
    _hadPending = pending;
  }

  void _refreshCloud() {
    if (!widget.account.signedIn) return;
    unawaited(widget.cloud?.load());
    unawaited(widget.server?.measure());
  }

  /// Tocar el rótulo de arriba a la izquierda: de Local al servidor y al revés.
  void _switchSide() {
    setState(() {
      _cloudSide = !_cloudSide;
      _staged = null;
      _pickLocal.clear();
      _pickCloud.clear();
    });
    if (_cloudSide) {
      _refreshCloud();
    } else {
      final vault = widget.vault;
      if (vault != null && vault.root != null) unawaited(vault.refresh());
    }
  }

  void _clearStage() => setState(() => _staged = null);

  /// «Atrás» dentro de la sección: primero cierra lo del centro, luego sube de carpeta.
  bool _back() {
    if (_staged != null) {
      _clearStage();
      return true;
    }
    if (_cloudSide && _kind != null) {
      setState(() => _kind = null);
      return true;
    }
    final vault = widget.vault;
    if (!_cloudSide && vault != null && vault.canGoUp) {
      unawaited(vault.up());
      return true;
    }
    return false;
  }

  /// ¿Ya no queda nada que cerrar dentro? Entonces «atrás» sale de la sección.
  bool get _atRoot {
    if (_staged != null) return false;
    if (_cloudSide) return _kind == null;
    return !(widget.vault?.canGoUp ?? false);
  }

  @override
  Widget build(BuildContext context) {
    // lo de fuera escucha a la carpeta: si se puede subir o no cambia lo que hace «atrás»
    return ListenableBuilder(
      listenable: Listenable.merge([?widget.vault, ?widget.cloud, ?widget.server, ?widget.system, ?widget.chat]),
      builder: (context, _) => PopScope(
        canPop: _atRoot,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _back();
        },
        child: _cloudSide ? _cloud(context) : _local(context),
      ),
    );
  }

  Quota? _filesQuota() => widget.server?.quotaList.where((q) => q.id == QuotaId.files).firstOrNull;

  /// El modelo del lado abierto (el teléfono o el servidor), girando sobre su suelo en el centro.
  Widget _model(BuildContext context) {
    final c = context.colors;
    final files = widget.cloud?.files ?? const <CloudFile>[];
    final CustomPainter painter = _cloudSide
        ? ServerModelPainter(color: c.accent, text: c.ink, stats: moduleStats(files), selected: _kind == null ? null : moduleOf(_kind!), labels: false, spin: _spin)
        : PhoneModelPainter(color: c.accent, active: true, spin: _spin);
    return HoloFloor(
      key: const Key('server-backdrop'),
      anchor: const Alignment(0, 0.8),
      horizon: 0.55,
      child: Padding(padding: const EdgeInsets.fromLTRB(8, 16, 8, 18), child: RepaintBoundary(child: CustomPaint(painter: painter, size: Size.infinite))),
    );
  }

  /// Un aviso de la lista (sin permiso, sin sesión): el texto y, debajo, su botón.
  Widget _notice(BuildContext context, {required Key key, required HoloGlyph glyph, required String text, Widget? button}) {
    final c = context.colors;
    return HoloPanel(
      key: key,
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              HoloIcon(glyph, size: 16),
              const SizedBox(width: 8),
              Expanded(child: Text(text, maxLines: 3, overflow: TextOverflow.ellipsis, style: Holo.text(size: 12.5, color: c.ink))),
            ],
          ),
          if (button != null) ...[const SizedBox(height: 6), Align(alignment: Alignment.centerRight, child: button)],
        ],
      ),
    );
  }

  // ---------- el teléfono ----------

  NavEntry _navOfVault(VaultEntry e) => NavEntry(
    id: e.uri,
    name: e.name,
    isDir: e.isDir,
    glyph: _glyphOfVault(e),
    size: e.isDir ? null : humanSize(e.size),
    date: vaultDate(e.modified),
    type: vaultTypeLabel(e),
    place: 'Este cel',
  );

  Widget _local(BuildContext context) {
    final vault = widget.vault;
    final stats = widget.system?.stats;
    if (vault == null) {
      return FileNavigator(
        key: const Key('local-navigator'),
        side: 'LOCAL',
        onSide: _switchSide,
        folders: const [],
        heading: 'Local',
        entries: const [],
        onOpen: (_) {},
        model: _model(context),
        empty: 'Este teléfono no deja abrir carpetas.',
      );
    }
    final root = vault.root;
    final trail = vault.trail;
    final entries = [for (final e in vault.entries) _navOfVault(e)];
    VaultEntry entryOf(NavEntry n) => vault.entries.firstWhere((e) => e.uri == n.id);
    final here = vault.here;
    final hereFavorite = here != null && vault.isFavorite(here.uri);

    // la izquierda: en la raíz, las carpetas principales; dentro de una carpeta, ella y las de su mismo nivel
    final List<NavSource> folders;
    final int? folder;
    final ValueChanged<int> onFolder;
    ValueChanged<int>? onFolderHold;
    String? parent;
    if (trail.isEmpty) {
      final sources = vault.sources;
      folders = [
        for (final f in sources)
          if (vault.volumes.contains(f))
            NavSource(
              label: f.name,
              subtitle: f == vault.volumes.first && stats?.storageTotal != null
                  ? '${humanSize(stats!.storageTotal! - (stats.storageFree ?? 0))} de ${humanSize(stats.storageTotal!)}'
                  : f.uri,
              ratio: f == vault.volumes.first ? stats?.storageUsed : null,
              glyph: f == vault.volumes.first ? HoloGlyph.phone : HoloGlyph.storage,
            )
          else
            NavSource(label: f.name, subtitle: 'Favorita', glyph: HoloGlyph.heartFull),
      ];
      final current = root == null ? -1 : sources.indexWhere((f) => f.uri == root.uri);
      folder = current < 0 ? null : current;
      onFolder = (i) => unawaited(vault.select(sources[i]));
      onFolderHold = (i) => unawaited(_favoriteMenu(sources[i]));
    } else {
      final siblings = vault.siblings.isEmpty ? [trail.last] : vault.siblings;
      folders = [for (final f in siblings) NavSource(label: f.name)];
      final current = siblings.indexWhere((f) => f.uri == trail.last.uri);
      folder = current < 0 ? null : current;
      onFolder = (i) => unawaited(vault.swap(siblings[i]));
      parent = trail.length >= 2 ? trail[trail.length - 2].name : (root?.name ?? 'Local');
    }

    Widget? notice;
    if (vault.allFiles == false) {
      notice = _notice(
        context,
        key: const Key('local-permission'),
        glyph: HoloGlyph.folder,
        text: 'Sin permiso para ver todas las carpetas.',
        button: HoloTextButton(key: const Key('local-allow'), label: 'Dar permiso', primary: true, onTap: () => unawaited(vault.askAllFiles())),
      );
    } else if (vault.lost) {
      notice = HoloTextButton(label: 'Esta carpeta ya no se puede abrir: elige otra', glyph: HoloGlyph.folder, danger: true, onTap: () => unawaited(vault.pick()));
    }
    return FileNavigator(
      key: const Key('local-navigator'),
      side: 'LOCAL',
      onSide: _switchSide,
      folders: folders,
      folder: folder,
      onFolder: onFolder,
      onFolderHold: onFolderHold,
      parent: parent,
      onParent: () => unawaited(vault.up()),
      heading: trail.isEmpty ? (root?.name ?? 'Local') : trail.last.name,
      model: _model(context),
      stage: _staged == null || _staged!.local == null ? null : _localStage(context, _staged!),
      active: _staged?.local == null ? null : _staged!.id,
      picked: _pickLocal,
      onPick: (e) => _pickToggle(_pickLocal, e),
      onSweep: (e) => _pickSweep(_pickLocal, e),
      onReset: () => setState(_pickLocal.clear),
      entries: root == null ? const [] : entries,
      loading: vault.loading,
      error: vault.error,
      empty: root == null ? (vault.allFiles == false ? '' : 'Elige una carpeta de la izquierda.') : 'Esta carpeta está vacía.',
      onOpen: (n) {
        final e = entryOf(n);
        if (e.isDir) {
          unawaited(vault.enter(e));
        } else {
          _stageLocal(e);
        }
      },
      onHold: (n) => _stageLocal(entryOf(n), info: true),
      notice: notice,
      toolbar: _pickLocal.isNotEmpty
          ? _pickBar(entries, _pickLocal, [
              NavAction(label: 'Al servidor', glyph: HoloGlyph.upload, onTap: () => unawaited(_uploadSelected([for (final e in entries) if (_pickLocal.contains(e.id)) entryOf(e)]))),
            ])
          : [
              if (here != null)
                hereFavorite
                    ? NavAction(label: 'Quitar de favoritas', glyph: HoloGlyph.heartFull, onTap: () => unawaited(vault.removeFavorite(here.uri)))
                    : NavAction(label: 'Añadir a favoritas', glyph: HoloGlyph.heart, onTap: () => unawaited(_addFavorite(here))),
              if (root != null) ...[
                NavAction(label: 'Traer archivos aquí', glyph: HoloGlyph.download, onTap: () => unawaited(_export())),
                NavAction(label: 'Volver a leer', glyph: HoloGlyph.refresh, onTap: () => unawaited(vault.refresh())),
              ],
              NavAction(label: 'Elegir con el selector', glyph: HoloGlyph.folder, onTap: () => unawaited(vault.pick())),
            ],
    );
  }

  /// Enseña un archivo del teléfono en el centro (o, con [info], su información). Lo que hay que leer se pide ya.
  void _stageLocal(VaultEntry e, {bool info = false}) {
    final vault = widget.vault!;
    final staged = _Staged(id: e.uri, info: info, local: e);
    if (info) {
      if (e.canShow) staged.bytes = vault.thumb(e);
    } else {
      switch (stageKindOf(name: e.name, mime: e.mime, size: e.size)) {
        case StageKind.image:
          staged.bytes = vault.read(e);
        case StageKind.text:
          staged.text = vault.read(e).then((b) => utf8.decode(b, allowMalformed: true));
        case StageKind.pdf || StageKind.video || StageKind.audio || StageKind.none:
          break;
      }
    }
    setState(() => _staged = staged);
  }

  Widget _localStage(BuildContext context, _Staged staged) {
    final vault = widget.vault!;
    final e = staged.local!;
    final key = ValueKey('stage-${staged.id}-${staged.info}');
    if (staged.info) {
      return FileStage(
        key: key,
        title: e.name,
        glyph: _glyphOfVault(e),
        label: 'INFO',
        onClose: _clearStage,
        child: StageInfo(
          entry: _navOfVault(e),
          preview: staged.bytes == null ? null : FutureBuilder<Uint8List>(future: staged.bytes, builder: (context, snap) => snap.hasData ? Image.memory(snap.data!, fit: BoxFit.cover, gaplessPlayback: true) : const SizedBox.shrink()),
          actions: _localActions(e),
        ),
      );
    }
    final kind = stageKindOf(name: e.name, mime: e.mime, size: e.size);
    final info = NavAction(label: 'Información', glyph: HoloGlyph.list, onTap: () => _stageLocal(e, info: true));
    final outside = NavAction(label: 'Abrir con otra app', glyph: HoloGlyph.share, onTap: () => unawaited(_openOutside(e)));
    return FileStage(
      key: key,
      title: e.name,
      glyph: _glyphOfVault(e),
      label: _stageLabel(kind),
      onClose: _clearStage,
      actions: [
        if (kind == StageKind.image) NavAction(label: 'Pantalla completa', glyph: HoloGlyph.search, onTap: () => unawaited(_openLocal(e))),
        info,
        if (kind != StageKind.none) outside,
      ],
      child: switch (kind) {
        StageKind.image => StageImage(bytes: staged.bytes),
        StageKind.pdf => StagePdf(load: (page) => vault.pdfPage(e.uri, page: page)),
        StageKind.text => StageText(text: staged.text!, markdown: _isMarkdown(e.name)),
        StageKind.video => StageMedia(create: () => widget.media(e.uri)),
        StageKind.audio => StageMedia(audio: true, create: () => widget.media(e.uri)),
        StageKind.none => StageNone(glyph: _glyphOfVault(e), onOpen: () => unawaited(_openOutside(e))),
      },
    );
  }

  /// Las acciones de un archivo o carpeta del teléfono (en su información).
  List<NavAction> _localActions(VaultEntry e) {
    final vault = widget.vault!;
    return [
      if (e.isDir) NavAction(label: 'Entrar', glyph: HoloGlyph.forward, primary: true, onTap: () {
        _clearStage();
        unawaited(vault.enter(e));
      }) else NavAction(label: 'Ver', glyph: HoloGlyph.forward, primary: true, onTap: () => _stageLocal(e)),
      if (e.isDir && !vault.isFavorite(e.uri)) NavAction(label: 'A favoritas', glyph: HoloGlyph.heart, onTap: () => unawaited(_addFavorite(VaultFolder(uri: e.uri, name: e.name)))),
      if (!e.isDir) NavAction(label: 'Compartir', glyph: HoloGlyph.share, onTap: () => unawaited(vault.share(e))),
      if (!e.isDir && widget.cloud != null) NavAction(label: 'Al servidor', glyph: HoloGlyph.upload, onTap: () => unawaited(_uploadLocal(e))),
      NavAction(label: 'Nombre', glyph: HoloGlyph.edit, onTap: () => unawaited(_renameLocal(e))),
      NavAction(label: 'Más', glyph: HoloGlyph.more, onTap: () => unawaited(showVaultActions(context, vault: vault, entry: e, cloud: widget.cloud, onOpen: () => _openLocal(e)))),
    ];
  }

  Future<void> _openOutside(VaultEntry e) async {
    final opened = await widget.vault!.open(e);
    if (!opened && mounted) holoToast(context, 'No hay ninguna app que abra este archivo.');
  }

  static bool _isMarkdown(String name) {
    final lower = name.toLowerCase();
    return lower.endsWith('.md') || lower.endsWith('.markdown');
  }

  static String _stageLabel(StageKind kind) => switch (kind) {
    StageKind.image => 'IMAGEN',
    StageKind.pdf => 'PDF',
    StageKind.text => 'TEXTO',
    StageKind.video => 'VÍDEO',
    StageKind.audio => 'AUDIO',
    StageKind.none => 'ARCHIVO',
  };

  Future<void> _addFavorite(VaultFolder folder) async {
    await widget.vault!.addFavorite(folder);
    if (mounted) holoToast(context, '«${folder.name}» está en tus favoritas.');
  }

  /// Mantener una carpeta principal: si es favorita, subirla de prioridad o quitarla.
  Future<void> _favoriteMenu(VaultFolder folder) async {
    final vault = widget.vault!;
    if (!vault.isFavorite(folder.uri)) return;
    final first = vault.favorites.firstOrNull?.uri == folder.uri;
    final choice = await showHoloMenu<String>(
      context,
      title: folder.name,
      items: [
        if (!first) const HoloMenuItem(value: 'up', label: 'Subir de prioridad', glyph: HoloGlyph.upload),
        const HoloMenuItem(value: 'remove', label: 'Quitar de favoritas', glyph: HoloGlyph.close, danger: true),
      ],
    );
    switch (choice) {
      case 'up':
        await vault.moveFavorite(folder.uri, -1);
      case 'remove':
        await vault.removeFavorite(folder.uri);
    }
  }

  HoloGlyph _glyphOfVault(VaultEntry e) {
    if (e.isDir) return HoloGlyph.folder;
    if (e.isImage) return HoloGlyph.image;
    if (e.isVideo) return HoloGlyph.video;
    if (e.isAudio) return HoloGlyph.audio;
    return HoloGlyph.file;
  }

  /// Abre un archivo del teléfono a pantalla completa: imágenes, vídeos, audios y textos aquí dentro; lo demás, con la app que tenga el
  /// teléfono.
  Future<void> _openLocal(VaultEntry entry) async {
    final vault = widget.vault!;
    final navigator = Navigator.of(context);
    if (entry.canShow) {
      final images = vault.images;
      final index = images.indexWhere((e) => e.uri == entry.uri);
      await navigator.push(QuickPageRoute<void>(builder: (_) => VaultViewerPage(controller: vault, images: images, index: index < 0 ? 0 : index, cloud: widget.cloud)));
      return;
    }
    if (entry.isVideo) {
      await navigator.push(QuickPageRoute<void>(builder: (_) => VaultVideoPage(controller: vault, entry: entry, cloud: widget.cloud)));
      return;
    }
    final player = widget.player;
    if (entry.isAudio && player != null) {
      final audios = [for (final e in vault.entries) if (e.isAudio) e];
      final index = audios.indexWhere((e) => e.uri == entry.uri);
      await navigator.push(QuickPageRoute<void>(builder: (_) => VaultAudioPage(controller: vault, player: player, entries: audios, index: index < 0 ? 0 : index, cloud: widget.cloud)));
      return;
    }
    if (entry.isText) {
      await navigator.push(QuickPageRoute<void>(builder: (_) => VaultTextPage(controller: vault, entry: entry, cloud: widget.cloud)));
      return;
    }
    await _openOutside(entry);
  }

  Future<void> _renameLocal(VaultEntry entry) async {
    final name = await askHoloText(context, title: 'Cambiar el nombre', initial: entry.name, confirm: 'Guardar');
    if (name == null || !mounted) return;
    final error = await widget.vault!.rename(entry, name);
    if (!mounted) return;
    if (error != null) return holoToast(context, error);
    if (_staged?.id == entry.uri) _clearStage(); // su dirección cambió
  }

  Future<void> _uploadLocal(VaultEntry entry) async {
    final cloud = widget.cloud!;
    if (entry.size > maxCloudUpload) return holoToast(context, '«${entry.name}» pesa más de ${humanSize(maxCloudUpload)}: no cabe en el servidor.');
    holoToast(context, 'Subiendo «${entry.name}» al servidor…');
    try {
      final bytes = await widget.vault!.read(entry);
      final error = await cloud.upload(name: entry.name, mime: entry.mime.isEmpty ? 'application/octet-stream' : entry.mime, bytes: bytes);
      if (mounted) holoToast(context, error ?? '«${entry.name}» ya está en el servidor.');
    } on VaultException catch (e) {
      if (mounted) holoToast(context, e.message);
    }
  }

  Future<void> _export() async {
    final result = await widget.vault!.exportHere();
    if (result != null && mounted) holoToast(context, exportSummary(result));
  }

  // ---------- el servidor ----------

  NavEntry _navOfCloud(CloudFile f) => NavEntry(
    id: f.id,
    name: f.name,
    isDir: false,
    glyph: _glyphOfKind(f.kind),
    size: humanSize(f.size),
    date: vaultDate(f.at.toLocal().millisecondsSinceEpoch),
    type: cloudKindLabel[f.kind]!,
    origin: f.from,
    place: f.places,
  );

  NavEntry _navOfKind(CloudKind k, List<CloudFile> inRoot) {
    final mine = [for (final f in inRoot) if (f.kind == k) f];
    return NavEntry(
      id: 'kind:${k.name}',
      name: cloudKindLabel[k]!,
      isDir: true,
      glyph: _glyphOfKind(k),
      type: 'Carpeta',
      count: mine.length,
      size: humanSize(mine.fold<int>(0, (n, f) => n + f.size)),
    );
  }

  void _openKind(CloudKind kind) => setState(() => _kind = kind);

  Widget _cloud(BuildContext context) {
    final cloud = widget.cloud;
    final signedIn = widget.account.signedIn;
    final all = cloud?.files ?? const <CloudFile>[];
    final quota = _filesQuota();
    final limit = quota?.limit;
    final inRoot = [for (final f in all) if (rootOf(f) == _root) f];
    final kinds = [for (final k in CloudKind.values) if (inRoot.any((f) => f.kind == k)) k];
    // si el tipo abierto se quedó vacío (se borró lo último), se vuelve a la raíz
    final kind = _kind != null && kinds.contains(_kind) ? _kind : null;
    final List<NavEntry> entries;
    if (kind == null) {
      entries = [for (final k in kinds) _navOfKind(k, inRoot)];
    } else {
      final files = [for (final f in inRoot) if (f.kind == kind) f]..sort((a, b) => b.at.compareTo(a.at));
      entries = [for (final f in files) _navOfCloud(f)];
    }
    CloudFile fileOf(NavEntry n) => all.firstWhere((f) => f.id == n.id);
    CloudKind kindOf(NavEntry n) => CloudKind.values.byName(n.id.substring('kind:'.length));

    // la izquierda: en la raíz, Servidor y Música; dentro de un tipo, los tipos de su parte
    final List<NavSource> folders;
    final ValueChanged<int> onFolder;
    if (kind == null) {
      folders = [
        for (final r in CloudRoot.values)
          () {
            final mine = [for (final f in all) if (rootOf(f) == r) f];
            final bytes = mine.fold<int>(0, (n, f) => n + f.size);
            return NavSource(
              label: cloudRootLabel[r]!,
              subtitle: '${mine.length} · ${humanSize(bytes)}',
              ratio: limit == null || limit <= 0 ? null : (bytes / limit).clamp(0.0, 1.0),
              glyph: switch (r) {
                CloudRoot.server => HoloGlyph.server,
                CloudRoot.music => HoloGlyph.music,
              },
            );
          }(),
      ];
      onFolder = (i) => setState(() {
        _root = CloudRoot.values[i];
        _kind = null;
      });
    } else {
      folders = [
        for (final k in kinds) NavSource(label: cloudKindLabel[k]!, subtitle: '${inRoot.where((f) => f.kind == k).length}', glyph: _glyphOfKind(k)),
      ];
      onFolder = (i) => _openKind(kinds[i]);
    }

    return FileNavigator(
      key: const Key('cloud-navigator'),
      side: 'SERVIDOR',
      onSide: _switchSide,
      folders: signedIn ? folders : const [],
      folder: kind == null ? _root.index : kinds.indexOf(kind),
      onFolder: onFolder,
      parent: kind == null ? null : cloudRootLabel[_root],
      onParent: () => setState(() => _kind = null),
      heading: kind == null ? cloudRootLabel[_root]! : cloudKindLabel[kind]!,
      model: _model(context),
      stage: _staged == null || (_staged!.remote == null && _staged!.kind == null) ? null : _cloudStage(context, _staged!, inRoot),
      active: _staged?.remote == null ? null : _staged!.id,
      picked: _pickCloud,
      onPick: (e) => _pickToggle(_pickCloud, e),
      onSweep: (e) => _pickSweep(_pickCloud, e),
      onReset: () => setState(_pickCloud.clear),
      entries: signedIn ? entries : const [],
      loading: cloud?.loading ?? false,
      error: cloud?.error,
      empty: !signedIn ? '' : (_root == CloudRoot.server ? 'Aún no hay archivos en el servidor.\nSube uno con el botón de arriba.' : 'No hay nada aquí.'),
      onOpen: (n) => n.isDir ? _openKind(kindOf(n)) : _stageCloud(fileOf(n)),
      onHold: (n) => n.isDir ? setState(() => _staged = _Staged(id: n.id, info: true, kind: kindOf(n))) : _stageCloud(fileOf(n), info: true),
      notice: signedIn
          ? null
          : _notice(
              context,
              key: const Key('cloud-signed-out'),
              glyph: HoloGlyph.lock,
              text: 'Sin sesión: entra para ver tus archivos del servidor.',
              button: widget.onSignIn == null ? null : HoloTextButton(key: const Key('cloud-sign-in'), label: 'Entrar', primary: true, onTap: widget.onSignIn),
            ),
      toolbar: _pickCloud.isNotEmpty
          ? _pickBar(entries, _pickCloud, [
              NavAction(label: 'Borrar', glyph: HoloGlyph.trash, danger: true, onTap: () => unawaited(_deleteCloudPicked([for (final e in entries) if (_pickCloud.contains(e.id) && !e.isDir) fileOf(e)]))),
            ])
          : [
              if (signedIn && _root == CloudRoot.server && (widget.chat != null || cloud != null))
                NavAction(label: 'Subir al servidor', glyph: HoloGlyph.upload, onTap: () => unawaited(widget.chat != null ? _sendToPc() : _uploadPicked())),
              if (signedIn) NavAction(label: 'Volver a leer', glyph: HoloGlyph.refresh, onTap: _refreshCloud),
            ],
    );
  }

  /// Enseña un archivo del servidor en el centro (o, con [info], su información). Su enlace (y lo que haya que bajar) se pide ya.
  void _stageCloud(CloudFile f, {bool info = false}) {
    final cloud = widget.cloud!;
    final staged = _Staged(id: f.id, info: info, remote: f);
    if (info) {
      if (f.kind == CloudKind.image) staged.url = cloud.thumbUrl(f);
    } else {
      final url = staged.url = cloud.url(f);
      Future<Uint8List> bytes() async {
        final where = await url;
        if (where == null) throw const VaultException('No se pudo abrir el archivo.');
        return widget.fetch(where);
      }

      switch (stageKindOf(name: f.name, mime: f.mime, size: f.size)) {
        case StageKind.text:
          staged.text = bytes().then((b) => utf8.decode(b, allowMalformed: true));
        case StageKind.pdf:
          // el PDF se baja una vez a un archivo y se pinta página a página
          staged.path = bytes().then((b) async {
            final dir = await getTemporaryDirectory();
            final file = File('${dir.path}/kyora_${f.id.replaceAll(RegExp(r'[^A-Za-z0-9]'), '_')}.pdf');
            await file.writeAsBytes(b, flush: true);
            return file.path;
          });
        case StageKind.image || StageKind.video || StageKind.audio || StageKind.none:
          break;
      }
    }
    setState(() => _staged = staged);
  }

  Widget _cloudStage(BuildContext context, _Staged staged, List<CloudFile> inRoot) {
    final key = ValueKey('stage-${staged.id}-${staged.info}');
    final kind = staged.kind;
    if (kind != null) {
      final nav = _navOfKind(kind, inRoot);
      return FileStage(
        key: key,
        title: nav.name,
        glyph: nav.icon,
        label: 'INFO',
        onClose: _clearStage,
        child: StageInfo(entry: nav, actions: [
          NavAction(label: 'Entrar', glyph: HoloGlyph.forward, primary: true, onTap: () {
            _clearStage();
            _openKind(kind);
          }),
        ]),
      );
    }
    final f = staged.remote!;
    Widget withUrl(Widget Function(String url) build) => FutureBuilder<String?>(
      future: staged.url,
      builder: (context, snap) => snap.connectionState != ConnectionState.done
          ? Center(child: Text('LEYENDO…', style: Holo.label(size: 11, color: context.colors.dim)))
          : snap.data == null
          ? Center(child: Text('No se pudo abrir el archivo.', key: const Key('stage-error'), style: Holo.text(size: 13.5, color: context.colors.warn)))
          : build(snap.data!),
    );
    if (staged.info) {
      return FileStage(
        key: key,
        title: f.name,
        glyph: _glyphOfKind(f.kind),
        label: 'INFO',
        onClose: _clearStage,
        child: StageInfo(
          entry: _navOfCloud(f),
          preview: staged.url == null
              ? null
              : FutureBuilder<String?>(
                  future: staged.url,
                  builder: (context, snap) => snap.data == null ? const SizedBox.shrink() : Image.network(snap.data!, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox.shrink()),
                ),
          actions: [
            NavAction(label: 'Ver', glyph: HoloGlyph.forward, primary: true, onTap: () => _stageCloud(f)),
            NavAction(label: 'Abrir', glyph: HoloGlyph.share, onTap: () => unawaited(_openCloud(f))),
            NavAction(label: 'Bajar', glyph: HoloGlyph.download, onTap: () => unawaited(_downloadCloud(f))),
            NavAction(label: 'Borrar', glyph: HoloGlyph.trash, danger: true, onTap: () => unawaited(_deleteCloud(f))),
          ],
        ),
      );
    }
    final kindOfStage = stageKindOf(name: f.name, mime: f.mime, size: f.size);
    final vault = widget.vault;
    return FileStage(
      key: key,
      title: f.name,
      glyph: _glyphOfKind(f.kind),
      label: _stageLabel(kindOfStage),
      onClose: _clearStage,
      actions: [
        if (kindOfStage == StageKind.image) NavAction(label: 'Pantalla completa', glyph: HoloGlyph.search, onTap: () => unawaited(_openCloud(f))),
        NavAction(label: 'Información', glyph: HoloGlyph.list, onTap: () => _stageCloud(f, info: true)),
        if (kindOfStage != StageKind.none && kindOfStage != StageKind.image) NavAction(label: 'Abrir con otra app', glyph: HoloGlyph.share, onTap: () => unawaited(_openCloud(f))),
      ],
      child: switch (kindOfStage) {
        StageKind.image => withUrl((url) => StageImage(provider: NetworkImage(url))),
        StageKind.pdf => vault == null
            ? StageNone(glyph: HoloGlyph.file, onOpen: () => unawaited(_openCloud(f)))
            : StagePdf(load: (page) async => vault.pdfPage(await staged.path!, page: page)),
        StageKind.text => StageText(text: staged.text!, markdown: _isMarkdown(f.name)),
        StageKind.video => withUrl((url) => StageMedia(create: () => widget.media(url))),
        StageKind.audio => withUrl((url) => StageMedia(audio: true, create: () => widget.media(url))),
        StageKind.none => StageNone(glyph: _glyphOfKind(f.kind), onOpen: () => unawaited(_openCloud(f))),
      },
    );
  }

  HoloGlyph _glyphOfKind(CloudKind k) => switch (k) {
    CloudKind.image => HoloGlyph.image,
    CloudKind.audio => HoloGlyph.audio,
    CloudKind.video => HoloGlyph.video,
    CloudKind.doc => HoloGlyph.file,
    CloudKind.other => HoloGlyph.folder,
  };

  Future<void> _openCloud(CloudFile file) async {
    final navigator = Navigator.of(context);
    final url = await widget.cloud!.url(file);
    if (!mounted) return;
    if (url == null) return holoToast(context, 'No se pudo abrir el archivo.');
    if (file.kind == CloudKind.image) {
      await navigator.push(MaterialPageRoute<void>(builder: (_) => ImageViewerPage(image: NetworkImage(url), title: file.name)));
      return;
    }
    final opened = await widget.openUrl(url);
    if (!opened && mounted) holoToast(context, 'No hay ninguna app que pueda abrir este archivo.');
  }

  Future<void> _downloadCloud(CloudFile file) async {
    final url = await widget.cloud!.url(file, download: true);
    final ok = url != null && await widget.openUrl(url);
    if (!ok && mounted) holoToast(context, 'No se pudo bajar el archivo.');
  }

  /// Sube las elegidas del teléfono al servidor, una a una (las carpetas se saltan).
  Future<void> _uploadSelected(List<VaultEntry> entries) async {
    setState(_pickLocal.clear);
    for (final e in entries.where((e) => !e.isDir)) {
      await _uploadLocal(e);
    }
  }

  /// Borra las elegidas del servidor con una sola confirmación.
  Future<void> _deleteCloudPicked(List<CloudFile> files) async {
    final sure = await confirmHolo(context, title: '¿Borrar ${files.length} del servidor?', subtitle: 'Se borran de verdad, para todos los que los tenían. No se puede deshacer.');
    if (!sure || !mounted) return;
    setState(() {
      _pickCloud.clear();
      if (files.any((f) => f.id == _staged?.id)) _staged = null;
    });
    final errors = <String>[];
    for (final file in files) {
      final error = await widget.cloud!.delete(file);
      if (error != null) errors.add(error);
    }
    if (mounted) holoToast(context, errors.isEmpty ? 'Se borraron ${files.length}.' : 'No se pudieron borrar ${errors.length}: ${errors.first}');
    unawaited(widget.server?.measure());
  }

  /// Las elegidas con dos dedos (ids de [NavEntry]), una por cada lista de archivos.
  final Set<String> _pickLocal = {};
  final Set<String> _pickCloud = {};

  void _pickToggle(Set<String> picks, NavEntry e) => setState(() {
    if (!picks.remove(e.id)) picks.add(e.id);
  });

  void _pickSweep(Set<String> picks, NavEntry e) {
    if (picks.contains(e.id)) return;
    setState(() => picks.add(e.id));
  }

  /// La cabecera de la lista mientras hay elegidas: cuántas, sus acciones y dejar de elegir.
  List<NavAction> _pickBar(List<NavEntry> entries, Set<String> picks, List<NavAction> actions) {
    final chosen = entries.where((e) => picks.contains(e.id)).length;
    return [
      NavAction(label: '$chosen elegidos', glyph: HoloGlyph.check, onTap: () {}),
      ...actions,
      NavAction(label: 'Dejar de elegir', glyph: HoloGlyph.close, onTap: () => setState(picks.clear)),
    ];
  }

  Future<void> _deleteCloud(CloudFile file) async {
    final sure = await confirmHolo(
      context,
      title: '¿Borrar del servidor?',
      subtitle: file.source == CloudSource.music
          ? '«${file.name}» se borra de verdad, para todos los que la tenían. No se puede deshacer.'
          : '«${file.name}» se borra de verdad del servidor (la PC conserva su copia). No se puede deshacer.',
    );
    if (!sure || !mounted) return;
    final error = await widget.cloud!.delete(file);
    if (!mounted) return;
    if (error == null && _staged?.id == file.id) _clearStage();
    holoToast(context, error ?? 'Se borró «${file.name}».');
    unawaited(widget.server?.measure());
  }

  /// Elige de dónde (galería, cámara, vídeo o archivo) y lo sube al servidor como un envío: la PC lo recibe (si no hay conexión, sale solo al
  /// volver).
  Future<void> _sendToPc() async {
    final source = await _pickSource('Subir al servidor');
    if (source == null || !mounted) return;
    final files = await widget.pick(source);
    if (files.isEmpty || !mounted) return;
    try {
      widget.chat!.send(files: files);
      holoToast(context, files.length == 1 ? 'Subiendo «${files.single.name}» al servidor…' : 'Subiendo ${files.length} archivos al servidor…');
    } on ChatException catch (e) {
      holoToast(context, e.message);
    }
  }

  Future<void> _uploadPicked() async {
    final source = await _pickSource('Subir al servidor');
    if (source == null || !mounted) return;
    final files = await widget.pick(source);
    for (final f in files) {
      if (!mounted) return;
      if (f.size > maxCloudUpload) {
        holoToast(context, '«${f.name}» pesa más de ${humanSize(maxCloudUpload)}: no cabe en el servidor.');
        continue;
      }
      final bytes = await File(f.path).readAsBytes();
      final error = await widget.cloud!.upload(name: f.name, mime: f.mime, bytes: bytes);
      if (mounted) holoToast(context, error ?? '«${f.name}» ya está en el servidor.');
    }
  }

  Future<PickSource?> _pickSource(String title) => showHoloMenu<PickSource>(
    context,
    title: title,
    items: const [
      HoloMenuItem(value: PickSource.gallery, label: 'Fotos y vídeos de la galería', glyph: HoloGlyph.image),
      HoloMenuItem(value: PickSource.camera, label: 'Hacer una foto', glyph: HoloGlyph.image),
      HoloMenuItem(value: PickSource.video, label: 'Grabar un vídeo', glyph: HoloGlyph.video),
      HoloMenuItem(value: PickSource.file, label: 'Cualquier archivo', glyph: HoloGlyph.file),
    ],
  );
}
