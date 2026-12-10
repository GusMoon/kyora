import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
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
import 'server_model.dart';
import '../widgets/hack_text.dart';

/// Abre una dirección con la app que toque (el navegador, un visor de PDF…). `true` si alguien la abrió.
typedef UrlOpener = Future<bool> Function(String url);

Future<bool> _launch(String url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

/// Elige archivos del teléfono para mandarlos (la galería, la cámara, cualquier archivo).
typedef FilePick = Future<List<OutgoingFile>> Function(PickSource source);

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

const _kindOfModule = {ServerModule.images: CloudKind.image, ServerModule.audio: CloudKind.audio, ServerModule.video: CloudKind.video, ServerModule.docs: CloudKind.doc};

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

/// **Server**: dos modelos de holograma sobre **un mismo suelo**: a la izquierda **el teléfono** (sus carpetas) y a la derecha **el servidor**
/// (el mismo modelo que el escritorio, con un módulo por tipo de archivo). Tocar el teléfono abre **Local**; tocar el servidor (o uno de sus
/// módulos, que filtra por ese tipo) abre **el servidor**. Al abrir uno, su modelo se queda **de fondo, girando despacio y atenuado** (para no
/// tapar el contenido) y delante va el navegador: la ruleta de carpetas y el panel de la derecha, desde donde se cambia entre Local y
/// Servidor.
///
/// * **Local**: todas las carpetas del teléfono (con el permiso de acceso a todos los archivos) y tus **favoritas** arriba, en tu orden. Ver
///   imágenes, vídeos, audios y textos, compartir, subir al servidor, cambiar nombres y traer archivos de otros sitios.
/// * **Servidor**: «Servidor» (todo lo que pasa entre el móvil y la PC) y «Música»; dentro, por tipo. Cada archivo dice **en qué
///   dispositivos está** (solo en el servidor, o también en la PC). Se abren, se bajan y se borran de verdad.
///
/// Con [focus] es **una sola de las dos** (la ficha «Archivos» del inicio abre Local y la ficha «Servidor», el servidor): se abre directamente
/// en su navegador, sin la escena ni el cambio entre Local y Servidor, y «atrás» desde su raíz sale de la sección ([onExit]).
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
    this.focus,
    this.onExit,
    this.openUrl = _launch,
    this.pick = pickOutgoing,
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

  /// Solo Local o solo el servidor (sin esto, la escena con los dos).
  final ServerFocus? focus;

  /// Salir de la sección (con [focus], «atrás» desde la raíz y el botón de volver).
  final VoidCallback? onExit;
  final UrlOpener openUrl;
  final FilePick pick;

  @override
  State<ServerSection> createState() => _ServerSectionState();
}

/// Lo que abre una ficha del inicio: los archivos del teléfono o los del servidor.
enum ServerFocus { local, cloud }

enum _View { scene, local, cloud }

class _ServerSectionState extends State<ServerSection> with WidgetsBindingObserver, TickerProviderStateMixin {
  _View _view = _View.scene;

  /// Al entrar, los módulos del servidor salen juntos y se separan.
  late final AnimationController _spread = AnimationController(vsync: this, duration: const Duration(milliseconds: 600));

  /// El giro del modelo de fondo (una vuelta cada [spinPeriod]); solo corre con algo abierto y con las animaciones encendidas.
  late final AnimationController _spin = AnimationController(vsync: this, duration: spinPeriod);
  bool _still = false;

  static const spinPeriod = Duration(seconds: 40);

  /// Lo apagado que queda el modelo de fondo (para no tapar el contenido).
  static const backdropOpacity = 0.34;
  CloudRoot _root = CloudRoot.server;
  CloudKind? _kind;
  StreamSubscription<String>? _chatNotices;
  bool _hadPending = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final still = _still = WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations;
    if (still) {
      _spread.value = 1;
    } else {
      unawaited(_spread.forward());
    }
    // una sola de las dos: se abre directamente en su navegador
    final focus = widget.focus;
    if (focus != null) {
      _view = focus == ServerFocus.local ? _View.local : _View.cloud;
      if (!still) unawaited(_spin.repeat());
    }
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
    _spread.dispose();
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

  /// Cambia lo que se ve y enciende o para el giro del modelo de fondo.
  void _go(_View view) {
    setState(() => _view = view);
    if (view == _View.scene) {
      _spin.stop();
    } else if (!_still && !_spin.isAnimating) {
      unawaited(_spin.repeat());
    }
  }

  void _show(_View view, {ServerModule? module}) {
    if (view == _View.cloud && module != null) {
      _root = CloudRoot.server;
      _kind = _kindOfModule[module];
    }
    _go(view);
    if (view == _View.cloud) _refreshCloud();
    if (view == _View.local) {
      final vault = widget.vault;
      if (vault != null && vault.root != null) unawaited(vault.refresh());
    }
  }

  /// «Atrás» dentro del Server: primero sube de carpeta, luego vuelve a la escena.
  bool _back() {
    if (_view == _View.cloud && _kind != null) {
      setState(() => _kind = null);
      return true;
    }
    final vault = widget.vault;
    if (_view == _View.local && vault != null && vault.canGoUp) {
      unawaited(vault.up());
      return true;
    }
    if (_view != _View.scene && widget.focus == null) {
      _go(_View.scene);
      return true;
    }
    return false;
  }

  /// El botón de volver del navegador: a la escena o, con una sola de las dos, fuera de la sección.
  void _leave() {
    if (widget.focus != null) {
      widget.onExit?.call();
    } else {
      _go(_View.scene);
    }
  }

  /// El cambio entre Local y Servidor (solo con los dos).
  List<String> get _switch => widget.focus == null ? _modes : const [];

  /// ¿Está en su raíz? (Con una sola de las dos: «atrás» ya no tiene nada que cerrar dentro y sale de la sección.)
  bool get _atRoot {
    if (_view == _View.scene) return true;
    if (widget.focus == null) return false;
    if (_view == _View.cloud) return _kind == null;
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
        child: _view == _View.scene
            ? _scene(context)
            : Stack(
                children: [
                  // el modelo abierto, de fondo: girando despacio y atenuado, a la izquierda del panel
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    right: FileNavigator.panelWidth + 20,
                    child: IgnorePointer(child: Opacity(opacity: backdropOpacity, child: _backdrop(context))),
                  ),
                  Positioned.fill(child: _view == _View.local ? _local(context) : _cloud(context)),
                ],
              ),
      ),
    );
  }

  // ---------- la escena ----------

  Quota? _filesQuota() => widget.server?.quotaList.where((q) => q.id == QuotaId.files).firstOrNull;

  /// El modelo de lo abierto, girando sobre el suelo (detrás del navegador).
  Widget _backdrop(BuildContext context) {
    final c = context.colors;
    final files = widget.cloud?.files ?? const <CloudFile>[];
    final CustomPainter painter = _view == _View.local
        ? PhoneModelPainter(color: c.accent, active: true, spin: _spin)
        : ServerModelPainter(
            color: c.accent,
            text: c.ink,
            stats: moduleStats(files),
            selected: _kind == null ? null : moduleOf(_kind!),
            labels: false,
            spin: _spin,
          );
    return HoloFloor(
      key: const Key('server-backdrop'),
      anchor: const Alignment(0, 0.8),
      horizon: 0.55,
      child: Padding(padding: const EdgeInsets.fromLTRB(12, 10, 12, 18), child: RepaintBoundary(child: CustomPaint(painter: painter, size: Size.infinite))),
    );
  }

  /// La escena: los dos modelos sobre un mismo suelo y, debajo, sus rótulos.
  Widget _scene(BuildContext context) {
    final c = context.colors;
    final vault = widget.vault;
    final stats = widget.system?.stats;
    final files = widget.cloud?.files ?? const <CloudFile>[];
    final quota = _filesQuota();
    final localLine = vault == null
        ? 'Sin carpetas'
        : vault.allFiles == false && vault.favorites.isEmpty
        ? 'Da permiso para ver las carpetas'
        : '${vault.root?.name ?? 'Teléfono'}${stats?.storageUsed == null ? '' : ' · ${percent(stats!.storageUsed!)} ocupado'}';
    final cloudLine = !widget.account.signedIn
        ? 'Sin sesión'
        : '${files.length} archivo${files.length == 1 ? '' : 's'}${quota == null ? '' : ' · ${percent(quota.ratio)} del plan'}';
    return Padding(
      key: const Key('server-scene'),
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('FIG 1', style: Holo.mono(size: 12, color: c.dim)),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '${files.length} en el servidor · ${widget.chat?.hasPending ?? false ? 'enviando…' : 'al día'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: Holo.mono(size: 12, color: c.dim),
                ),
              ),
            ],
          ),
          // un solo suelo para los dos
          Expanded(
            child: HoloFloor(
              anchor: const Alignment(0, 0.8),
              horizon: 0.5,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: 2,
                    child: _ModelTile(
                      key: const Key('server-phone'),
                      onTap: (_, _) => _show(_View.local),
                      painter: (_) => PhoneModelPainter(color: c.accent),
                    ),
                  ),
                  Expanded(
                    flex: 3,
                    child: _ModelTile(
                      key: const Key('server-cloud'),
                      onTap: (at, size) => _show(_View.cloud, module: size.isEmpty ? null : pickModule(serverPlan(size), at)),
                      painter: (_) => ServerModelPainter(color: c.accent, text: c.ink, stats: moduleStats(files), spread: _spread),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Row(
            children: [
              Expanded(flex: 2, child: _ModelLabel(key: const Key('server-phone-label'), label: 'LOCAL', caption: localLine, onTap: () => _show(_View.local))),
              Expanded(flex: 3, child: _ModelLabel(key: const Key('server-cloud-label'), label: 'SERVIDOR', caption: cloudLine, onTap: () => _show(_View.cloud))),
            ],
          ),
        ],
      ),
    );
  }

  /// Local · Servidor, en el panel de la derecha del navegador.
  static const _modes = ['LOCAL', 'SERVIDOR'];

  void _onMode(int i) => _show(i == 0 ? _View.local : _View.cloud);

  // ---------- el teléfono ----------

  Widget _local(BuildContext context) {
    final vault = widget.vault;
    final c = context.colors;
    final stats = widget.system?.stats;
    if (vault == null) {
      return FileNavigator(
        title: 'LOCAL',
        sources: const [],
        source: 0,
        trail: const [],
        entries: const [],
        onOpen: (_) {},
        onCrumb: (_) {},
        onBack: _leave,
        modes: _switch,
        onMode: _onMode,
        empty: 'Este teléfono no deja abrir carpetas.',
      );
    }
    final root = vault.root;
    final sources = vault.sources;
    final current = root == null ? 0 : sources.indexWhere((f) => f.uri == root.uri);
    final entries = [
      for (final e in vault.entries)
        NavEntry(
          id: e.uri,
          name: e.name,
          isDir: e.isDir,
          glyph: _glyphOfVault(e),
          size: e.isDir ? null : humanSize(e.size),
          date: vaultDate(e.modified),
          type: vaultTypeLabel(e),
          place: 'Este cel',
        ),
    ];
    VaultEntry entryOf(NavEntry n) => vault.entries.firstWhere((e) => e.uri == n.id);
    final here = vault.here;
    final hereFavorite = here != null && vault.isFavorite(here.uri);
    Widget? notice;
    if (vault.allFiles == false) {
      notice = HoloPanel(
        key: const Key('local-permission'),
        padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
        child: Row(
          children: [
            const HoloIcon(HoloGlyph.folder, size: 18),
            const SizedBox(width: 8),
            Expanded(child: Text('Sin permiso para ver todas las carpetas.', maxLines: 2, overflow: TextOverflow.ellipsis, style: Holo.text(size: 12.5, color: c.ink))),
            const SizedBox(width: 6),
            HoloTextButton(key: const Key('local-allow'), label: 'Dar permiso', primary: true, onTap: () => unawaited(vault.askAllFiles())),
          ],
        ),
      );
    } else if (vault.lost) {
      notice = HoloTextButton(label: 'Esta carpeta ya no se puede abrir: elige otra fuente', glyph: HoloGlyph.folder, danger: true, onTap: () => unawaited(vault.pick()));
    }
    return FileNavigator(
      key: const Key('local-navigator'),
      title: 'LOCAL · TELÉFONO',
      picked: _pickLocal,
      onPick: (e) => _pickToggle(_pickLocal, e),
      onSweep: (e) => _pickSweep(_pickLocal, e),
      onReset: () => setState(_pickLocal.clear),
      modes: _switch,
      onMode: _onMode,
      sources: [
        for (final f in sources)
          if (vault.volumes.contains(f))
            NavSource(
              label: f.name,
              subtitle: f == vault.volumes.first && stats?.storageTotal != null
                  ? '${humanSize(stats!.storageTotal! - (stats.storageFree ?? 0))} de ${humanSize(stats.storageTotal!)}'
                  : f.uri,
              ratio: f == vault.volumes.first ? stats?.storageUsed : null,
              glyph: HoloGlyph.phone,
            )
          else
            NavSource(label: '★ ${f.name}', subtitle: 'Favorita', glyph: HoloGlyph.folder),
      ],
      source: current < 0 ? 0 : current,
      onSource: (i) => unawaited(vault.select(sources[i])),
      onSourceHold: (i) => unawaited(_favoriteMenu(sources[i])),
      trail: [for (final e in vault.trail) e.name],
      entries: root == null ? const [] : entries,
      loading: vault.loading,
      error: vault.error,
      empty: root == null ? (vault.allFiles == false ? '' : 'Elige una fuente en el panel de la derecha.') : 'Esta carpeta está vacía.',
      onBack: _leave,
      onCrumb: (depth) => unawaited(vault.goTo(depth)),
      onOpen: (n) {
        final e = entryOf(n);
        if (e.isDir) {
          unawaited(vault.enter(e));
        } else {
          unawaited(_openLocal(e));
        }
      },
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
      preview: (n) {
        final e = entryOf(n);
        if (!e.canShow) return null;
        return FutureBuilder(
          future: vault.thumb(e),
          builder: (context, snap) => snap.hasData ? Image.memory(snap.data!, fit: BoxFit.cover, gaplessPlayback: true) : const SizedBox.shrink(),
        );
      },
      actionsFor: (n) {
        final e = entryOf(n);
        return [
          NavAction(label: e.isDir ? 'Entrar' : 'Abrir', glyph: HoloGlyph.forward, primary: true, onTap: () => e.isDir ? unawaited(vault.enter(e)) : unawaited(_openLocal(e))),
          if (e.isDir && !vault.isFavorite(e.uri)) NavAction(label: 'A favoritas', glyph: HoloGlyph.heart, onTap: () => unawaited(_addFavorite(VaultFolder(uri: e.uri, name: e.name)))),
          if (!e.isDir) NavAction(label: 'Compartir', glyph: HoloGlyph.share, onTap: () => unawaited(vault.share(e))),
          if (!e.isDir && widget.cloud != null) NavAction(label: 'Al servidor', glyph: HoloGlyph.upload, onTap: () => unawaited(_uploadLocal(e))),
          NavAction(label: 'Nombre', glyph: HoloGlyph.edit, onTap: () => unawaited(_renameLocal(e))),
          NavAction(label: 'Más', glyph: HoloGlyph.more, onTap: () => unawaited(showVaultActions(context, vault: vault, entry: e, cloud: widget.cloud, onOpen: () => _openLocal(e)))),
        ];
      },
    );
  }

  Future<void> _addFavorite(VaultFolder folder) async {
    await widget.vault!.addFavorite(folder);
    if (mounted) holoToast(context, '«${folder.name}» está en tus favoritas.');
  }

  /// Mantener una fuente: si es favorita, subirla de prioridad o quitarla.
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

  /// Abre un archivo del teléfono: imágenes, vídeos, audios y textos aquí dentro; lo demás, con la app que tenga el teléfono.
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
    final opened = await vault.open(entry);
    if (!opened && mounted) holoToast(context, 'No hay ninguna app que abra este archivo.');
  }

  Future<void> _renameLocal(VaultEntry entry) async {
    final name = await askHoloText(context, title: 'Cambiar el nombre', initial: entry.name, confirm: 'Guardar');
    if (name == null || !mounted) return;
    final error = await widget.vault!.rename(entry, name);
    if (error != null && mounted) holoToast(context, error);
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

  Widget _cloud(BuildContext context) {
    final c = context.colors;
    final cloud = widget.cloud;
    final signedIn = widget.account.signedIn;
    final all = cloud?.files ?? const <CloudFile>[];
    final quota = _filesQuota();
    final limit = quota?.limit;
    final inRoot = [for (final f in all) if (rootOf(f) == _root) f];
    final kinds = [for (final k in CloudKind.values) if (inRoot.any((f) => f.kind == k)) k];
    final List<NavEntry> entries;
    if (_kind == null) {
      entries = [
        for (final k in kinds)
          NavEntry(
            id: 'kind:${k.name}',
            name: cloudKindLabel[k]!,
            isDir: true,
            glyph: _glyphOfKind(k),
            type: 'Carpeta',
            count: inRoot.where((f) => f.kind == k).length,
            size: humanSize(inRoot.where((f) => f.kind == k).fold<int>(0, (n, f) => n + f.size)),
          ),
      ];
    } else {
      final files = [for (final f in inRoot) if (f.kind == _kind) f]..sort((a, b) => b.at.compareTo(a.at));
      entries = [
        for (final f in files)
          NavEntry(
            id: f.id,
            name: f.name,
            isDir: false,
            glyph: _glyphOfKind(f.kind),
            size: humanSize(f.size),
            date: vaultDate(f.at.toLocal().millisecondsSinceEpoch),
            type: cloudKindLabel[f.kind]!,
            origin: f.from,
            place: f.places,
          ),
      ];
    }
    CloudFile fileOf(NavEntry n) => all.firstWhere((f) => f.id == n.id);
    return FileNavigator(
      key: const Key('cloud-navigator'),
      title: 'SERVIDOR',
      picked: _pickCloud,
      onPick: (e) => _pickToggle(_pickCloud, e),
      onSweep: (e) => _pickSweep(_pickCloud, e),
      onReset: () => setState(_pickCloud.clear),
      modes: _switch,
      mode: 1,
      onMode: _onMode,
      sources: [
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
      ],
      source: _root.index,
      onSource: (i) => setState(() {
        _root = CloudRoot.values[i];
        _kind = null;
      }),
      trail: [if (_kind != null) cloudKindLabel[_kind]!],
      entries: signedIn ? entries : const [],
      loading: cloud?.loading ?? false,
      error: cloud?.error,
      empty: !signedIn ? '' : (_root == CloudRoot.server ? 'Aún no hay archivos en el servidor.\nSube uno con el botón de arriba.' : 'No hay nada aquí.'),
      onBack: () {
        _kind = null;
        _leave();
      },
      onCrumb: (depth) => setState(() => _kind = depth == 0 ? null : _kind),
      onOpen: (n) {
        if (n.isDir) {
          setState(() => _kind = CloudKind.values.byName(n.id.substring('kind:'.length)));
        } else {
          unawaited(_openCloud(fileOf(n)));
        }
      },
      notice: signedIn
          ? null
          : HoloPanel(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  const HoloIcon(HoloGlyph.lock, size: 24),
                  const SizedBox(width: 14),
                  Expanded(child: Text('Sin sesión: entra para ver tus archivos del servidor.', style: Holo.text(size: 15, color: c.ink))),
                  if (widget.onSignIn != null) HoloTextButton(key: const Key('cloud-sign-in'), label: 'Entrar', primary: true, onTap: widget.onSignIn),
                ],
              ),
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
      preview: (n) {
        if (n.isDir || cloud == null) return null;
        final f = fileOf(n);
        if (f.kind != CloudKind.image) return null;
        return FutureBuilder<String?>(
          future: cloud.thumbUrl(f),
          builder: (context, snap) => snap.data == null ? const SizedBox.shrink() : Image.network(snap.data!, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox.shrink()),
        );
      },
      actionsFor: (n) {
        if (n.isDir) {
          return [NavAction(label: 'Entrar', glyph: HoloGlyph.forward, primary: true, onTap: () => setState(() => _kind = CloudKind.values.byName(n.id.substring('kind:'.length))))];
        }
        final f = fileOf(n);
        return [
          NavAction(label: 'Abrir', glyph: HoloGlyph.forward, primary: true, onTap: () => unawaited(_openCloud(f))),
          NavAction(label: 'Bajar', glyph: HoloGlyph.download, onTap: () => unawaited(_downloadCloud(f))),
          NavAction(label: 'Borrar', glyph: HoloGlyph.trash, danger: true, onTap: () => unawaited(_deleteCloud(f))),
        ];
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
    setState(_pickCloud.clear);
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

  /// La barra de arriba mientras hay elegidas: cuántas, sus acciones y dejar de elegir.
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
    if (mounted) holoToast(context, error ?? 'Se borró «${file.name}».');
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

/// Un modelo de la escena (el suelo es uno para los dos). `onTap` recibe dónde se tocó (dentro del dibujo) y su tamaño, para saber qué parte
/// se tocó.
class _ModelTile extends StatelessWidget {
  const _ModelTile({super.key, required this.painter, required this.onTap});

  final CustomPainter Function(Size size) painter;
  final void Function(Offset at, Size size) onTap;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) => onTap(d.localPosition, box.biggest),
        child: RepaintBoundary(child: CustomPaint(painter: painter(box.biggest), size: Size.infinite)),
      ),
    );
  }
}

/// El rótulo de un modelo, debajo del suelo: su nombre y una línea. También lo abre.
class _ModelLabel extends StatelessWidget {
  const _ModelLabel({super.key, required this.label, required this.caption, required this.onTap});

  final String label;
  final String caption;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        children: [
          HackText(label, style: Holo.label(size: 14, color: c.ink)),
          const SizedBox(height: 4),
          Text(caption, maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.mono(size: 12, color: c.dim)),
        ],
      ),
    );
  }
}
