import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/claude_model_store.dart';
import '../../data/gesture_settings.dart';
import '../../data/speech_input.dart';
import '../../models/bridge.dart';
import '../../state/bridge_controller.dart';
import '../../state/claude_controller.dart';
import '../../state/dictation.dart';
import '../../theme.dart';
import '../../util/format.dart';
import '../holo/holo.dart';
import '../holo/holo_icons.dart';
import '../holo/holo_menu.dart';
import '../holo/holo_panel.dart';
import '../server/file_navigator.dart' show confirmHolo;
import 'pc_browser.dart';

/// **Claude**: Claude Code de tu PC, **un chat por proyecto**.
///
/// * A la izquierda, **el estado** de la PC y de Claude y **los proyectos abiertos**. «+» abre otro: en el panel del chat salen las carpetas
///   de la PC y se elige una; si está dentro de un repositorio (`kyora\Platform\Mobile`), se abre el proyecto entero (`kyora`). Mantener un
///   proyecto lo quita de la lista.
/// * A la derecha, **el chat del proyecto**: sus avisos, tus prompts y las peticiones de Claude (un permiso se contesta con *Aceptar*,
///   *Denegar* o *En la PC*; una pregunta, con sus opciones), de todo el proyecto y sus subcarpetas. Abajo, el **compositor** con el
///   **modelo** y **«@»** para mencionar una carpeta o un archivo del proyecto.
///
/// Desde el móvil se sigue siempre **el último chat** del proyecto: si la PC lo sigue, el prompt va a su sesión (lo recibe al terminar su
/// turno); si no, Kyora de escritorio lo reabre (o abre el primero) **en segundo plano**. Todo solo con «Control móvil» encendido.
class ChatSection extends StatefulWidget {
  const ChatSection({super.key, required this.controller, this.bridge, this.speech, this.now, this.models});

  final ClaudeController controller;

  /// El puente con la PC. Sin él no hay estado de la PC, ni proyectos, ni compositor (solo los avisos de siempre).
  final BridgeController? bridge;

  /// De dónde sale el dictado (el micrófono). Sin él no hay botón de micrófono.
  final SpeechInput? speech;
  final DateTime Function()? now;

  /// Dónde se recuerda el modelo elegido. Sin él, se elige cada vez.
  final ClaudeModelStore? models;

  @override
  State<ChatSection> createState() => _ChatSectionState();
}

/// Algo de la línea de tiempo: un aviso de Claude o una petición (un prompt tuyo, un permiso, una pregunta).
sealed class _Item {
  DateTime get at;
}

class _NoteItem extends _Item {
  _NoteItem(this.note);

  final ClaudeNote note;

  @override
  DateTime get at => note.at;
}

class _RequestItem extends _Item {
  _RequestItem(this.request);

  final ClaudeRequest request;

  @override
  DateTime get at => request.createdAt;
}

/// Lo que enseña el panel de la derecha: el chat, o las carpetas de la PC para abrir un proyecto o mencionar algo.
enum _Pane { chat, open, mention }

class _ChatSectionState extends State<ChatSection> {
  /// El proyecto elegido (`null` = el usado más hace poco).
  String? _project;

  _Pane _pane = _Pane.chat;

  /// El modelo elegido ('' = el de siempre de Claude Code).
  String _model = '';

  final _text = TextEditingController();
  final _focus = FocusNode();
  bool _sending = false;
  late final Dictation? _dictation = widget.speech == null
      ? null
      : Dictation(
          widget.speech!,
          onChange: ({required text}) {
            if (mounted) setState(() {});
          },
          onMessage: (message) {
            if (mounted) holoToast(context, message);
          },
        );

  bool get _listening => _dictation?.listening ?? false;

  ClaudeController get _c => widget.controller;
  BridgeController? get _b => widget.bridge;

  @override
  void initState() {
    super.initState();
    unawaited(_c.catchUp());
    unawaited(_b?.start());
    unawaited(_loadModel());
  }

  Future<void> _loadModel() async {
    final saved = await widget.models?.load();
    if (saved != null && mounted) setState(() => _model = saved);
  }

  @override
  void dispose() {
    _dictation?.dispose();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  // ---------- avisos ----------

  Future<void> _noteMenu(ClaudeNote note) async {
    unawaited(HapticFeedback.selectionClick());
    final choice = await showHoloMenu<String>(
      context,
      title: note.title,
      items: const [
        HoloMenuItem(value: 'copy', label: 'Copiar el texto', glyph: HoloGlyph.file),
        HoloMenuItem(value: 'delete', label: 'Borrar este aviso', glyph: HoloGlyph.trash, danger: true),
      ],
    );
    if (!mounted) return;
    if (choice == 'copy') {
      await Clipboard.setData(ClipboardData(text: '${note.title}\n\n${note.text}'.trim()));
      if (mounted) holoToast(context, 'Copiado.');
    } else if (choice == 'delete') {
      await _c.delete(note.id);
    }
  }

  bool get _hasMessages => _c.notes.isNotEmpty || (_b?.requests.isNotEmpty ?? false);

  /// Borra **todos** los mensajes: los avisos de Claude y tus prompts, permisos y preguntas, de todos los proyectos.
  Future<void> _clear() async {
    if (!_hasMessages) return;
    if (!await confirmHolo(
      context,
      title: '¿Borrar todos los mensajes?',
      subtitle: 'Los avisos de Claude, tus prompts y los permisos de todos los proyectos. Se borran del servidor y no se puede deshacer.',
      yes: 'Borrar todo',
    )) {
      return;
    }
    final error = await _b?.clearMessages();
    await _c.deleteAll();
    if (error != null && mounted) holoToast(context, error);
  }

  // ---------- proyectos ----------

  /// Los proyectos abiertos y, mientras Claude espere tu respuesta en uno que no lo está, ese también (para no dejarlo esperando). Sin el
  /// puente, los de los avisos.
  List<ProjectView> _projects(BridgeController? b) {
    if (b == null) {
      final names = <String>{};
      return [for (final n in _c.notes) if (n.project.isNotEmpty && names.add(n.project.toLowerCase())) ProjectView(n.project, '', n.at, [])];
    }
    final list = b.projects;
    for (final r in b.asks) {
      if (r.project.isNotEmpty && b.projectFor(r.project, list) == null) list.add(ProjectView(r.project, '', r.createdAt, []));
    }
    return list;
  }

  /// El proyecto de un aviso o una petición (uno de una subcarpeta, como «Mobile», cuenta como el de su proyecto).
  String _owner(BridgeController? b, String project, List<ProjectView> projects) =>
      b == null || project.isEmpty ? project : (b.projectFor(project, projects) ?? project);

  ProjectView? _current(List<ProjectView> projects) =>
      projects.where((p) => p.name.toLowerCase() == _project?.toLowerCase()).firstOrNull ?? projects.firstOrNull;

  String? _chatState(BridgeController b, ProjectChat chat) {
    final s = chat.session;
    if (s == null || !b.liveSessions.contains(s)) return null;
    return switch (b.stateOf(s)) {
      SessionState.waiting => 'espera tu prompt',
      SessionState.working => 'trabajando',
      SessionState.asking => 'pide permiso',
      SessionState.idle => 'inactivo',
      SessionState.ended => null,
    };
  }

  Future<void> _projectMenu(BridgeController b, ProjectView p) async {
    if (p.path.isEmpty) return;
    unawaited(HapticFeedback.selectionClick());
    final choice = await showHoloMenu<String>(
      context,
      title: p.name,
      subtitle: p.path,
      items: const [HoloMenuItem(value: 'close', label: 'Quitar de la lista', glyph: HoloGlyph.close, danger: true)],
    );
    if (choice != 'close' || !mounted) return;
    final error = await b.closeProject(p);
    if (error != null && mounted) holoToast(context, error);
  }

  Future<void> _pickModel() async {
    final choice = await showHoloMenu<String>(
      context,
      title: 'Modelo de Claude',
      subtitle: 'Con el que se abre o sigue el chat desde aquí. Si el chat va con otro, la PC lo reanuda con este.',
      items: [for (final m in claudeModels) HoloMenuItem(value: m.id, label: m.label, glyph: HoloGlyph.speed, selected: m.id == _model)],
    );
    if (choice == null || !mounted) return;
    setState(() => _model = choice);
    unawaited(widget.models?.save(choice));
  }

  Future<void> _open(BridgeController b, String path) async {
    final opened = await b.openProject(path);
    if (!mounted) return;
    if (opened.error != null) return holoToast(context, opened.error!);
    setState(() {
      _project = opened.name;
      _pane = _Pane.chat;
    });
  }

  Future<void> _newFolder(BridgeController b, String parent) async {
    final name = await askHoloText(context, title: 'Proyecto nuevo', hint: 'Nombre de la carpeta', confirm: 'Crear');
    if (name == null || !mounted) return;
    final made = await b.newProject(parent, name);
    if (!mounted) return;
    if (made.error != null) return holoToast(context, made.error!);
    setState(() {
      _project = made.name;
      _pane = _Pane.chat;
    });
  }

  /// Pone «@ruta» (relativa al proyecto, con «/») en el campo, donde está el cursor.
  void _mention(ProjectView project, String path) {
    var rel = path.substring(project.path.length.clamp(0, path.length)).replaceAll('\\', '/');
    while (rel.startsWith('/')) {
      rel = rel.substring(1);
    }
    if (!pathInside(path, project.path) || rel.isEmpty) rel = path.replaceAll('\\', '/');
    final insert = '@$rel ';
    final value = _text.value;
    final at = value.selection.isValid ? value.selection.start : value.text.length;
    final before = value.text.substring(0, at);
    final glue = before.isEmpty || before.endsWith(' ') ? '' : ' ';
    final text = '$before$glue$insert${value.text.substring(at)}';
    _text.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: (before + glue + insert).length));
    setState(() => _pane = _Pane.chat);
  }

  Future<void> _send(BridgeController b, ProjectView? project) async {
    final text = _text.text.trim();
    if (text.isEmpty || _sending) return;
    if (project == null) return holoToast(context, 'Abre un proyecto.');
    setState(() => _sending = true);
    final error = await b.sendToProject(text, project: project, model: _model);
    if (!mounted) return;
    setState(() => _sending = false);
    if (error != null) return holoToast(context, error);
    _text.clear();
    _focus.unfocus();
  }

  Future<void> _decide(BridgeController b, ClaudeRequest r, Decision d) async {
    unawaited(HapticFeedback.mediumImpact());
    final error = await b.decide(r, d);
    if (error != null && mounted) holoToast(context, error);
  }

  Future<void> _choose(BridgeController b, ClaudeRequest r, String option) async {
    unawaited(HapticFeedback.mediumImpact());
    final error = await b.choose(r, option);
    if (error != null && mounted) holoToast(context, error);
  }

  Future<void> _toggleRemote(BridgeController b, bool on) async {
    final error = await b.setRemote(on);
    if (error != null && mounted) holoToast(context, error);
  }

  // ---------- voz ----------

  Future<void> _toggleMic() async {
    final dictation = _dictation;
    if (dictation == null) return;
    if (!dictation.listening) _focus.unfocus();
    await dictation.toggle(_text);
  }

  // ---------- pantalla ----------

  List<_Item> _timeline(BridgeController? b, ProjectView? project, List<ProjectView> projects) {
    if (project == null) return [];
    final name = project.name.toLowerCase();
    bool mine(String p) => _owner(b, p, projects).toLowerCase() == name;
    final items = <_Item>[
      for (final n in _c.notes) if (mine(n.project)) _NoteItem(n),
      if (b != null)
        for (final r in b.requests) if (r.project.isEmpty || mine(r.project)) _RequestItem(r),
    ];
    items.sort((a, c) => c.at.compareTo(a.at)); // el más nuevo primero (la lista va al revés)
    return items;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_c, ?_b]),
      builder: (context, _) {
        final projects = _projects(_b);
        final project = _current(projects);
        final width = MediaQuery.sizeOf(context).width;
        final sideWidth = (width * 0.25).clamp(170.0, 230.0);
        final b = _b;
        // sin proyectos abiertos (y con la PC a la vista), el panel ya enseña las carpetas para abrir uno
        final pane = b != null && projects.isEmpty && b.pcOnline && b.loaded && !b.projectsMissing ? _Pane.open : _pane;
        return Padding(
          key: const Key('chat-section'),
          padding: const EdgeInsets.fromLTRB(14, 2, 14, 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(width: sideWidth, child: _side(context, projects, project)),
              const SizedBox(width: 12),
              Expanded(
                child: b != null && pane != _Pane.chat && (pane == _Pane.open || project != null)
                    ? HoloPanel(padding: const EdgeInsets.fromLTRB(10, 8, 8, 8), child: _browser(b, pane, project, cancellable: projects.isNotEmpty))
                    : _conversation(context, project, projects),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Las carpetas de la PC en el panel del chat: para abrir un proyecto o para mencionar algo del proyecto.
  Widget _browser(BridgeController b, _Pane pane, ProjectView? project, {required bool cancellable}) {
    void cancel() => setState(() => _pane = _Pane.chat);
    if (pane == _Pane.mention && project != null) {
      return PcBrowser(
        key: ValueKey('mention-${project.path}'),
        bridge: b,
        title: 'Mencionar en ${project.name}',
        pickLabel: 'Mencionar esta carpeta',
        start: project.path,
        floor: project.path,
        files: true,
        onPick: (path) => _mention(project, path),
        onCancel: cancel,
      );
    }
    final last = b.opened.firstOrNull;
    final start = last == null ? '' : (last.replaceAll('/', '\\').contains('\\') ? last.substring(0, last.replaceAll('/', '\\').lastIndexOf('\\') + 1) : '');
    return PcBrowser(
      key: const ValueKey('open-project'),
      bridge: b,
      title: 'Abrir proyecto',
      pickLabel: 'Abrir este proyecto',
      start: start,
      onPick: (path) => unawaited(_open(b, path)),
      onCancel: cancellable ? cancel : null,
      onNewFolder: (parent) => unawaited(_newFolder(b, parent)),
    );
  }

  /// La columna de la izquierda: el estado de la PC y de Claude, y los proyectos abiertos.
  Widget _side(BuildContext context, List<ProjectView> projects, ProjectView? current) {
    final c = context.colors;
    final b = _b;
    Widget tile(ProjectView p) {
      final selected = identical(p, current);
      final asks = b == null ? 0 : b.asks.where((r) => _owner(b, r.project, projects).toLowerCase() == p.name.toLowerCase()).length;
      final latest = p.chats.firstOrNull;
      final state = b == null || latest == null ? null : _chatState(b, latest);
      final detail = state ?? (p.path.isEmpty ? 'avisos' : (latest == null ? 'sin chat todavía' : 'último: ${dayLabel(latest.updatedAt, now: widget.now?.call())} ${clockText(latest.updatedAt)}'));
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: HoloTap(
          key: Key('claude-project-${p.name}'),
          onTap: () => setState(() {
            _project = p.name;
            _pane = _Pane.chat;
          }),
          onLongPress: b == null ? null : () => unawaited(_projectMenu(b, p)),
          builder: (context, pressed) => HoloPanel(
            active: selected || pressed,
            glow: selected,
            radius: 10,
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
            child: Row(
              children: [
                HoloIcon(p.path.isEmpty ? HoloGlyph.chat : HoloGlyph.folder, size: 16, color: selected ? c.accent : c.ink),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(p.name.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.label(size: 10, color: c.ink, glow: false)),
                      Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.mono(size: 10, color: state == null ? c.dim : c.accent)),
                    ],
                  ),
                ),
                if (asks > 0)
                  Container(
                    key: Key('claude-asks-${p.name}'),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(color: c.warn.withValues(alpha: 0.22), borderRadius: BorderRadius.circular(10)),
                    child: Text('$asks', style: Holo.mono(size: 10.5, color: c.warn)),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    final empty = b == null
        ? 'Aún no hay avisos.'
        : b.projectsMissing
        ? 'Falta actualizar el servidor para abrir proyectos.'
        : !b.pcOnline
        ? 'Enciende la PC para abrir un proyecto.'
        : 'Elige la carpeta de tu proyecto a la derecha.';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (b != null) _PcStatus(bridge: b),
        if (b != null) const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: Text('PROYECTOS', style: Holo.label(size: 10, color: c.dim, glow: false))),
            if (b != null)
              HoloIconButton(
                key: const Key('claude-open'),
                size: 28,
                active: _pane == _Pane.open,
                icon: HoloIcon(HoloGlyph.plus, size: 14, color: c.ink),
                onTap: () => setState(() => _pane = _pane == _Pane.open ? _Pane.chat : _Pane.open),
                tooltip: 'Abrir un proyecto',
              ),
          ],
        ),
        const SizedBox(height: 4),
        Expanded(
          child: projects.isEmpty
              ? Padding(padding: const EdgeInsets.only(top: 8), child: Text(empty, key: const Key('claude-projects-empty'), style: Holo.text(size: 13, color: c.dim)))
              : ListView(padding: EdgeInsets.zero, children: [for (final p in projects) tile(p)]),
        ),
      ],
    );
  }

  Widget _conversation(BuildContext context, ProjectView? project, List<ProjectView> projects) {
    final c = context.colors;
    final b = _b;
    final items = _timeline(b, project, projects);
    return HoloPanel(
      padding: const EdgeInsets.fromLTRB(10, 6, 8, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text((project?.name ?? 'Claude').toUpperCase(), key: const Key('claude-title'), maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.label(size: 11.5, color: c.accent))),
              if (b != null) ...[
                Text('CONTROL MÓVIL', style: Holo.label(size: 9, color: b.remote ? c.accent : c.dim, glow: false)),
                SizedBox(
                  height: 28,
                  child: FittedBox(
                    child: Switch(key: const Key('chat-remote'), value: b.remote, onChanged: (on) => unawaited(_toggleRemote(b, on))),
                  ),
                ),
                const SizedBox(width: 4),
              ],
              HoloIconButton(
                key: const Key('chat-listen'),
                size: 30,
                active: _c.listening,
                icon: HoloIcon(_c.listening ? HoloGlyph.bell : HoloGlyph.bellOff, size: 15, color: _c.listening ? c.accent : c.dim),
                onTap: () => unawaited(_c.setListening(!_c.listening)),
                tooltip: _c.listening ? 'Escuchando en segundo plano' : 'Solo con la app abierta',
              ),
              HoloIconButton(
                key: const Key('chat-refresh'),
                size: 30,
                icon: HoloIcon(HoloGlyph.refresh, size: 15, color: c.ink),
                onTap: () {
                  unawaited(_c.catchUp());
                  unawaited(b?.refresh());
                },
                tooltip: 'Volver a leer',
              ),
              HoloIconButton(key: const Key('chat-clear'), size: 30, icon: HoloIcon(HoloGlyph.trash, size: 15, color: c.ink), onTap: _hasMessages ? () => unawaited(_clear()) : null, tooltip: 'Borrar todos los mensajes'),
            ],
          ),
          const HoloLine(glow: false),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _c.error ??
                              (_c.loading
                                  ? 'LEYENDO…'
                                  : project == null
                                  ? (b == null ? 'Aún no hay avisos.\nLlegan cuando Claude Code termina o pide permiso en tu PC.' : 'Abre un proyecto para hablar con Claude.')
                                  : 'Nada todavía en ${project.name}.\nEscribe abajo para empezar.'),
                          key: const Key('chat-empty'),
                          textAlign: TextAlign.center,
                          style: Holo.text(size: 14, color: _c.error != null ? c.warn : c.dim),
                        ),
                        if (_c.error != null) ...[
                          const SizedBox(height: 10),
                          HoloTextButton(key: const Key('chat-retry'), label: 'Reintentar', onTap: () => unawaited(_c.start())),
                        ],
                      ],
                    ),
                  )
                : ListView.builder(
                    key: const Key('chat-list'),
                    reverse: true, // lo más nuevo abajo, como una conversación
                    padding: const EdgeInsets.only(top: 6, right: 4),
                    itemCount: items.length,
                    itemBuilder: (context, i) => switch (items[i]) {
                      _NoteItem(:final note) => _Bubble(note: note, showProject: false, now: widget.now, onMenu: () => unawaited(_noteMenu(note))),
                      _RequestItem(:final request) => _RequestCard(
                        request: request,
                        now: widget.now,
                        onDecide: b == null ? null : (d) => unawaited(_decide(b, request, d)),
                        onChoose: b == null ? null : (o) => unawaited(_choose(b, request, o)),
                      ),
                    },
                  ),
          ),
          if (b != null) b.remote ? _composer(context, b, project) : _remoteOff(context, b),
        ],
      ),
    );
  }


  /// Con «Control móvil» apagado no hay dónde escribir: solo una franja que lo dice y lo enciende.
  Widget _remoteOff(BuildContext context, BridgeController b) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 2),
      child: HoloPanel(
        key: const Key('chat-remote-off'),
        glow: false,
        radius: 12,
        fill: 0.6,
        padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
        child: Row(
          children: [
            HoloIcon(HoloGlyph.chat, size: 18, color: c.dim),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('CONTROL MÓVIL APAGADO', style: Holo.label(size: 10, color: c.ink, glow: false)),
                  Text('Enciéndelo para escribirle a Claude desde aquí', maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.text(size: 12, color: c.dim)),
                ],
              ),
            ),
            HoloTextButton(key: const Key('chat-remote-on'), label: 'Encender', primary: true, onTap: () => unawaited(_toggleRemote(b, true))),
          ],
        ),
      ),
    );
  }

  /// El compositor: el modelo, «@» (mencionar), el campo, el micrófono y enviar, en una tarjeta del holograma. Lo que pasará al enviar va
  /// en el campo.
  Widget _composer(BuildContext context, BridgeController b, ProjectView? project) {
    final c = context.colors;
    final canSend = b.canWrite && project != null && project.path.isNotEmpty;
    final chat = project?.chats.firstOrNull;
    final state = chat?.session != null && b.liveSessions.contains(chat!.session) ? b.stateOf(chat.session!) : null;
    final hint = !b.pcOnline
        ? 'La PC está apagada: no se puede enviar'
        : project == null || project.path.isEmpty
        ? 'Abre un proyecto para escribirle a Claude'
        : chat == null
        ? 'Primer mensaje de ${project.name}: la PC abre el chat en segundo plano'
        : switch (state) {
            SessionState.waiting => 'Escribe un prompt para Claude',
            SessionState.working || SessionState.asking => 'Claude trabaja: lo recibirá al terminar su turno',
            _ => 'Al enviar, la PC retoma el chat de ${project.name}',
          };
    // los arrastres de lado dentro del compositor se quedan en él
    return GestureDetector(
      onHorizontalDragUpdate: (_) {},
      child: Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 2),
        child: HoloPanel(
          glow: false,
          radius: 22,
          active: _listening,
          fill: 0.7,
          padding: const EdgeInsets.fromLTRB(8, 4, 4, 4),
          child: Row(
            children: [
              _Chip(key: const Key('claude-model'), glyph: HoloGlyph.speed, label: modelLabel(_model).toUpperCase(), onTap: () => unawaited(_pickModel()), maxWidth: 160),
              const SizedBox(width: 4),
              HoloIconButton(
                key: const Key('claude-mention'),
                size: 32,
                icon: Text('@', style: Holo.label(size: 15, color: canSend ? c.ink : c.dim, glow: false)),
                onTap: canSend ? () => setState(() => _pane = _Pane.mention) : null,
                tooltip: 'Mencionar una carpeta o un archivo',
              ),
              const SizedBox(width: 6),
              Expanded(
                child: TextField(
                  key: const Key('chat-input'),
                  controller: _text,
                  focusNode: _focus,
                  enabled: canSend,
                  minLines: 1,
                  maxLines: 3,
                  textCapitalization: TextCapitalization.sentences,
                  style: Holo.text(size: 15),
                  decoration: InputDecoration.collapsed(hintText: _listening ? 'Escuchando…' : hint, hintStyle: Holo.text(size: 14, color: c.dim)),
                  onSubmitted: (_) => unawaited(_send(b, project)),
                ),
              ),
              if (widget.speech != null) ...[
                const SizedBox(width: 6),
                HoloIconButton(
                  key: const Key('chat-mic'),
                  size: 36,
                  ring: true,
                  active: _listening,
                  icon: HoloIcon(HoloGlyph.mic, size: 18, color: _listening ? c.accent : c.ink),
                  onTap: canSend ? () => unawaited(_toggleMic()) : null,
                  tooltip: _listening ? 'Parar' : 'Dictar',
                ),
              ],
              const SizedBox(width: 6),
              HoloIconButton(
                key: const Key('chat-send'),
                size: 36,
                ring: true,
                icon: HoloIcon(HoloGlyph.send, size: 18, color: c.ink),
                onTap: canSend && !_sending ? () => unawaited(_send(b, project)) : null,
                tooltip: 'Enviar a Claude',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Una pastilla que se toca para elegir algo (el chat, el modelo).
class _Chip extends StatelessWidget {
  const _Chip({super.key, required this.glyph, required this.label, required this.onTap, this.maxWidth = 220});

  final HoloGlyph glyph;
  final String label;
  final VoidCallback? onTap;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return HoloTap(
      onTap: onTap,
      builder: (context, pressed) => Container(
        constraints: BoxConstraints(maxWidth: maxWidth),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: c.accent.withValues(alpha: pressed ? 0.22 : 0.1),
          border: Border.all(color: c.accent.withValues(alpha: onTap == null ? 0.2 : 0.6)),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            HoloIcon(glyph, size: 12, color: c.accent),
            const SizedBox(width: 5),
            Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.label(size: 9.5, color: c.ink, glow: false))),
          ],
        ),
      ),
    );
  }
}

/// Si la PC está encendida y qué hace Claude, arriba a la izquierda.
class _PcStatus extends StatelessWidget {
  const _PcStatus({required this.bridge});

  final BridgeController bridge;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // Solo el estado, sin explicaciones técnicas (ni lo que diga Supabase): en línea, apagada, o sin saberlo
    final (label, color) = switch (bridge.presence) {
      PcPresence.online => ('PC EN LÍNEA', c.ok),
      PcPresence.offline => ('PC APAGADA', c.warn),
      PcPresence.never => ('SIN SEÑAL DE LA PC', c.dim),
      PcPresence.unknown => (bridge.error == null ? 'COMPROBANDO…' : 'SIN CONEXIÓN', c.dim),
    };
    final session = bridge.liveSessions.where((s) => bridge.stateOf(s) == bridge.headline).firstOrNull;
    final claude = switch (bridge.headline) {
      SessionState.working => 'Claude trabajando',
      SessionState.waiting => 'Esperando tu prompt',
      SessionState.asking => 'Pide permiso',
      SessionState.idle => 'Claude inactivo',
      _ => bridge.pcOnline ? 'Sin sesiones de Claude' : '',
    };
    return HoloPanel(
      key: const Key('chat-pc-status'),
      radius: 10,
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(width: 9, height: 9, decoration: BoxDecoration(shape: BoxShape.circle, color: color, boxShadow: [BoxShadow(color: color.withValues(alpha: 0.7), blurRadius: 6)])),
              const SizedBox(width: 8),
              Expanded(child: Text(label, key: const Key('chat-pc-label'), maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.label(size: 10.5, color: c.ink, glow: false))),
            ],
          ),
          if (claude.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(
                session == null || session.project.isEmpty ? claude : '$claude · ${session.project}',
                key: const Key('chat-claude-status'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Holo.text(size: 12, color: bridge.pcOnline ? c.accent : c.dim),
              ),
            ),
        ],
      ),
    );
  }
}

/// Un aviso como una burbuja: el icono de lo que pasó, el título, la hora y el texto.
class _Bubble extends StatelessWidget {
  const _Bubble({required this.note, required this.showProject, required this.onMenu, this.now});

  final ClaudeNote note;
  final bool showProject;
  final VoidCallback onMenu;
  final DateTime Function()? now;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = switch (note.kind) {
      'permission' => c.warn,
      'done' => c.ok,
      _ => c.accent,
    };
    final glyph = switch (note.kind) {
      'permission' => HoloGlyph.warn,
      'done' => HoloGlyph.check,
      _ => HoloGlyph.chat,
    };
    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: GestureDetector(
          key: Key('chat-note-${note.id}'),
          onLongPress: GestureScope.of(context).isOn(Gesture.chatHold) ? onMenu : null,
          child: Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.09),
              borderRadius: const BorderRadius.only(topLeft: Radius.circular(4), topRight: Radius.circular(14), bottomLeft: Radius.circular(14), bottomRight: Radius.circular(14)),
              border: Border.all(color: color.withValues(alpha: 0.45)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    HoloIcon(glyph, size: 15, color: color),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        showProject ? note.title : (note.kind == 'permission' ? 'Pide permiso' : note.kind == 'done' ? 'Terminó' : 'Aviso'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Holo.label(size: 10.5, color: color, glow: false),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text('${dayLabel(note.at, now: now?.call())} · ${clockText(note.at)}', style: Holo.mono(size: 11, color: c.dim)),
                  ],
                ),
                if (note.text.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(note.text, style: Holo.text(size: 14, color: c.ink, height: 1.35)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Una petición: tu prompt (burbuja a la derecha) o un permiso o pregunta de Claude con sus botones.
class _RequestCard extends StatelessWidget {
  const _RequestCard({required this.request, required this.onDecide, required this.onChoose, this.now});

  final ClaudeRequest request;
  final ValueChanged<Decision>? onDecide;
  final ValueChanged<String>? onChoose;
  final DateTime Function()? now;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final r = request;
    final live = r.liveAt(now?.call() ?? DateTime.now());
    final lapsed = r.pending && !live; // el servidor aún no la marcó, pero ya pasó su hora
    if (r.kind == RequestKind.prompt) {
      final state = switch (r.status) {
        RequestStatus.pending when lapsed => 'Caducó sin entregarse',
        RequestStatus.pending when r.newChat => 'La PC está abriendo el chat…',
        RequestStatus.pending => 'Esperando a que Claude termine su turno…',
        RequestStatus.consumed || RequestStatus.answered => 'Entregado a Claude',
        RequestStatus.expired => 'Caducó sin entregarse',
      };
      return Align(
        alignment: Alignment.centerRight,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Container(
            key: Key('chat-prompt-${r.id}'),
            margin: const EdgeInsets.only(bottom: 8, left: 40),
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            decoration: BoxDecoration(
              color: c.accent.withValues(alpha: 0.18),
              borderRadius: const BorderRadius.only(topLeft: Radius.circular(14), topRight: Radius.circular(4), bottomLeft: Radius.circular(14), bottomRight: Radius.circular(14)),
              border: Border.all(color: c.accent.withValues(alpha: 0.7)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(r.summary, style: Holo.text(size: 14, color: c.ink, height: 1.35)),
                const SizedBox(height: 4),
                Text('${clockText(r.createdAt)} · $state', style: Holo.mono(size: 10.5, color: r.status == RequestStatus.expired || lapsed ? c.warn : c.dim)),
              ],
            ),
          ),
        ),
      );
    }
    final isQuestion = r.kind == RequestKind.question;
    final result = switch ((r.status, r.decision, r.answer?['option'])) {
      (RequestStatus.answered, Decision.allow, _) => 'Aceptado desde el móvil',
      (RequestStatus.answered, Decision.deny, _) => 'Denegado desde el móvil',
      (RequestStatus.answered, Decision.delegate, _) => 'Dejado en la PC',
      (RequestStatus.answered, _, final Object option) => 'Elegiste: $option',
      (RequestStatus.expired, _, _) || (RequestStatus.pending, _, _) when lapsed => 'Caducó (se contestó en la PC o nadie respondió)',
      _ => null,
    };
    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Container(
          key: Key('chat-request-${r.id}'),
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          decoration: BoxDecoration(
            color: c.warn.withValues(alpha: live ? 0.12 : 0.05),
            borderRadius: const BorderRadius.only(topLeft: Radius.circular(4), topRight: Radius.circular(14), bottomLeft: Radius.circular(14), bottomRight: Radius.circular(14)),
            border: Border.all(color: c.warn.withValues(alpha: live ? 0.8 : 0.3)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  HoloIcon(isQuestion ? HoloGlyph.chat : HoloGlyph.warn, size: 15, color: c.warn),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      '${r.project.isEmpty ? 'Claude Code' : r.project} · ${isQuestion ? 'pregunta' : 'pide permiso'}${r.toolName.isEmpty ? '' : ' · ${r.toolName}'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Holo.label(size: 10.5, color: c.warn, glow: false),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(clockText(r.createdAt), style: Holo.mono(size: 11, color: c.dim)),
                ],
              ),
              if (r.summary.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(r.summary, maxLines: 6, overflow: TextOverflow.ellipsis, style: Holo.mono(size: 12.5, color: c.ink)),
              ],
              const SizedBox(height: 8),
              if (live)
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (isQuestion)
                      for (var i = 0; i < r.options.length; i++)
                        HoloTextButton(key: Key('chat-option-${r.id}-$i'), label: r.options[i], primary: i == 0, onTap: onChoose == null ? null : () => onChoose!(r.options[i])),
                    if (!isQuestion) ...[
                      HoloTextButton(key: Key('chat-allow-${r.id}'), label: 'Aceptar', glyph: HoloGlyph.check, primary: true, onTap: onDecide == null ? null : () => onDecide!(Decision.allow)),
                      HoloTextButton(key: Key('chat-deny-${r.id}'), label: 'Denegar', glyph: HoloGlyph.close, danger: true, onTap: onDecide == null ? null : () => onDecide!(Decision.deny)),
                    ],
                    HoloTextButton(key: Key('chat-delegate-${r.id}'), label: 'En la PC', glyph: HoloGlyph.phone, onTap: onDecide == null ? null : () => onDecide!(Decision.delegate)),
                  ],
                )
              else if (result != null)
                Text(result, key: Key('chat-result-${r.id}'), style: Holo.mono(size: 11, color: c.dim)),
            ],
          ),
        ),
      ),
    );
  }
}
