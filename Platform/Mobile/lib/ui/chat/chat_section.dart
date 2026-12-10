import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/gesture_settings.dart';
import '../../data/speech_input.dart';
import '../../models/bridge.dart';
import '../../state/bridge_controller.dart';
import '../../state/claude_controller.dart';
import '../../state/contacts_controller.dart';
import '../../state/dictation.dart';
import '../../theme.dart';
import '../../util/format.dart';
import '../holo/holo.dart';
import '../holo/holo_icons.dart';
import '../holo/holo_menu.dart';
import '../holo/holo_panel.dart';
import '../server/file_navigator.dart' show confirmHolo;
import 'contacts_pane.dart';

/// **Chat**: Claude Code de tu PC como una conversación.
///
/// * A la izquierda, **el estado**: si la PC está encendida (Kyora de escritorio manda un «sigo aquí» cada 30 s; sin él, «apagada» y cuánto
///   hace que se la vio), qué hace Claude (trabajando, esperando tu prompt, pidiendo permiso) y los **proyectos** con cuántos avisos tiene cada uno.
/// * A la derecha, la **conversación**: los avisos de Claude, tus prompts y las **peticiones** (un permiso se contesta con *Aceptar*,
///   *Denegar* o *En la PC*; una pregunta, con sus opciones). Abajo, el **compositor**: escribir o dictar un prompt.
///
/// Un prompt entra en Claude Code **cuando termina su turno** y solo con «Control desde el móvil» encendido (si no, los hooks de la PC no
/// esperan nada). Mantener una burbuja deja copiarla o borrarla.
class ChatSection extends StatefulWidget {
  const ChatSection({super.key, required this.controller, this.bridge, this.speech, this.now, this.contacts});

  final ClaudeController controller;

  /// El puente con la PC. Sin él no hay estado de la PC ni compositor (solo los avisos de siempre).
  final BridgeController? bridge;

  /// De dónde sale el dictado (el micrófono). Sin él no hay botón de micrófono.
  final SpeechInput? speech;
  final DateTime Function()? now;

  /// La agenda del teléfono (pestaña «Contactos»). Sin ella, el Chat es solo «Trabajo».
  final ContactsController? contacts;

  @override
  State<ChatSection> createState() => _ChatSectionState();
}

/// Algo de la línea de tiempo: un aviso de Claude o una petición (un prompt tuyo, un permiso, una pregunta).
sealed class _Item {
  DateTime get at;
  String get project;
}

class _NoteItem extends _Item {
  _NoteItem(this.note);

  final ClaudeNote note;

  @override
  DateTime get at => note.at;

  @override
  String get project => note.project;
}

class _RequestItem extends _Item {
  _RequestItem(this.request);

  final ClaudeRequest request;

  @override
  DateTime get at => request.createdAt;

  @override
  String get project => request.project;
}

class _ChatSectionState extends State<ChatSection> {
  /// La pestaña abierta: `false` = Trabajo (Claude Code), `true` = Contactos.
  bool _contactsTab = false;

  /// El proyecto elegido (`null` = todos).
  String? _project;

  /// La sesión a la que va el prompt (`null` = la primera que espere).
  String? _target;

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

  Future<void> _clear() async {
    if (_c.notes.isEmpty) return;
    if (!await confirmHolo(context, title: '¿Borrar todos los avisos?', subtitle: 'Se borran del servidor. No se puede deshacer.', yes: 'Borrar todo')) return;
    await _c.deleteAll();
  }

  // ---------- el puente ----------

  /// La sesión a la que irá el prompt: la elegida, si sigue a la vista, o la primera (las que ya esperan van antes que las que trabajan).
  /// Un prompt siempre lleva una sesión concreta: así no puede entrar en otra que no era.
  ClaudeSession? _targetSession(BridgeController b) {
    final reachable = b.reachable;
    if (_target != null) {
      final chosen = [...reachable, ...b.resumable].where((s) => s.id == _target).firstOrNull;
      if (chosen != null) return chosen;
    }
    return reachable.firstOrNull ?? b.resumable.firstOrNull; // sin nadie esperando, la más reciente de las inactivas (se reanuda)
  }

  Future<void> _pickTarget(BridgeController b) async {
    final reachable = b.reachable;
    final choice = await showHoloMenu<String>(
      context,
      title: 'Enviar a…',
      subtitle: 'Las que esperan tu prompt lo reciben al momento; las que trabajan, cuando terminen su turno; las inactivas se reanudan desde la PC.',
      items: [
        const HoloMenuItem(value: '', label: 'La primera disponible', glyph: HoloGlyph.forward),
        for (final s in reachable)
          HoloMenuItem(value: s.id, label: '${s.project.isEmpty ? 'Claude Code' : s.project} · ${b.stateOf(s) == SessionState.waiting ? 'espera' : 'trabaja'}', glyph: HoloGlyph.chat, selected: s.id == _target),
        for (final s in b.resumable)
          HoloMenuItem(value: s.id, label: '${s.project.isEmpty ? 'Claude Code' : s.project} · inactiva (se reanuda)', glyph: HoloGlyph.refresh, selected: s.id == _target),
      ],
    );
    if (choice != null && mounted) setState(() => _target = choice.isEmpty ? null : choice);
  }

  Future<void> _send(BridgeController b) async {
    final text = _text.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    final error = await b.sendPrompt(text, session: _targetSession(b));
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

  List<_Item> _timeline(BridgeController? b) {
    final items = <_Item>[
      for (final n in _c.notes) _NoteItem(n),
      if (b != null)
        for (final r in b.requests) _RequestItem(r),
    ];
    items.sort((a, c) => c.at.compareTo(a.at)); // el más nuevo primero (la lista va al revés)
    return [for (final i in items) if (_project == null || i.project == _project || (i is _RequestItem && i.project.isEmpty)) i];
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_c, ?_b]),
      builder: (context, _) {
        final notes = _c.notes;
        final projects = <String, int>{};
        for (final n in notes) {
          projects[n.project] = (projects[n.project] ?? 0) + 1;
        }
        if (_project != null && !projects.containsKey(_project)) _project = null;
        final width = MediaQuery.sizeOf(context).width;
        final sideWidth = (width * 0.25).clamp(170.0, 230.0);
        final contacts = widget.contacts;
        if (contacts != null && _contactsTab) {
          return Padding(
            key: const Key('chat-section'),
            padding: const EdgeInsets.fromLTRB(14, 2, 14, 6),
            child: ContactsPane(controller: contacts, sideWidth: sideWidth, tabs: _tabs(context)),
          );
        }
        return Padding(
          key: const Key('chat-section'),
          padding: const EdgeInsets.fromLTRB(14, 2, 14, 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(width: sideWidth, child: _side(context, notes, projects)),
              const SizedBox(width: 12),
              Expanded(child: _conversation(context)),
            ],
          ),
        );
      },
    );
  }

  /// La columna de la izquierda: el estado de la PC y de Claude, y los proyectos.
  Widget _side(BuildContext context, List<ClaudeNote> all, Map<String, int> projects) {
    final c = context.colors;
    final b = _b;
    Widget thread(String? project, int count, ClaudeNote? last) {
      final selected = _project == project;
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: HoloTap(
          key: Key('chat-thread-${project ?? 'all'}'),
          onTap: () => setState(() => _project = project),
          builder: (context, pressed) => HoloPanel(
            active: selected || pressed,
            glow: selected,
            radius: 10,
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
            child: Row(
              children: [
                HoloIcon(project == null ? HoloGlyph.list : HoloGlyph.chat, size: 16, color: selected ? c.accent : c.ink),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text((project ?? 'Todos').toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.label(size: 10, color: c.ink, glow: false)),
                      if (last != null)
                        Text(
                          '${last.kind == 'permission' ? 'pide permiso' : last.kind == 'done' ? 'terminó' : 'aviso'} · ${clockText(last.at)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Holo.mono(size: 10, color: c.dim),
                        ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(color: c.accent.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(10)),
                  child: Text('$count', style: Holo.mono(size: 10.5, color: c.accent)),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.contacts != null) ...[_tabs(context), const SizedBox(height: 8)],
        if (b != null) _PcStatus(bridge: b),
        if (b != null) const SizedBox(height: 8),
        Expanded(
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              thread(null, all.length, all.firstOrNull),
              for (final entry in projects.entries) thread(entry.key, entry.value, all.where((n) => n.project == entry.key).firstOrNull),
            ],
          ),
        ),
      ],
    );
  }

  /// «TRABAJO · CONTACTOS», arriba a la izquierda.
  Widget _tabs(BuildContext context) {
    final c = context.colors;
    Widget tab(String label, bool contacts, HoloGlyph glyph) {
      final on = _contactsTab == contacts;
      return Expanded(
        child: HoloTap(
          key: Key(contacts ? 'chat-tab-contacts' : 'chat-tab-work'),
          onTap: () => setState(() => _contactsTab = contacts),
          builder: (context, pressed) => HoloPanel(
            active: on || pressed,
            glow: on,
            radius: 9,
            fill: on ? 1 : 0.4,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                HoloIcon(glyph, size: 14, color: on ? c.accent : c.dim),
                const SizedBox(width: 5),
                Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(label, style: Holo.label(size: 10, color: on ? c.accent : c.ink, glow: false)))),
              ],
            ),
          ),
        ),
      );
    }

    return Row(
      key: const Key('chat-tabs'),
      children: [tab('TRABAJO', false, HoloGlyph.chat), const SizedBox(width: 6), tab('CONTACTOS', true, HoloGlyph.users)],
    );
  }

  Widget _conversation(BuildContext context) {
    final c = context.colors;
    final b = _b;
    final items = _timeline(b);
    final canSend = b != null && b.canPrompt;
    return HoloPanel(
      padding: const EdgeInsets.fromLTRB(10, 6, 8, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text((_project ?? 'Todo Claude Code').toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.label(size: 11.5, color: c.accent))),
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
              HoloIconButton(key: const Key('chat-clear'), size: 30, icon: HoloIcon(HoloGlyph.trash, size: 15, color: c.ink), onTap: _c.notes.isEmpty ? null : () => unawaited(_clear()), tooltip: 'Borrar los avisos'),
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
                          _c.error ?? (_c.loading ? 'LEYENDO…' : 'Aún no hay avisos.\nLlegan cuando Claude Code termina o pide permiso en tu PC.'),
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
                      _NoteItem(:final note) => _Bubble(note: note, showProject: _project == null, now: widget.now, onMenu: () => unawaited(_noteMenu(note))),
                      _RequestItem(:final request) => _RequestCard(
                        request: request,
                        now: widget.now,
                        onDecide: b == null ? null : (d) => unawaited(_decide(b, request, d)),
                        onChoose: b == null ? null : (o) => unawaited(_choose(b, request, o)),
                      ),
                    },
                  ),
          ),
          if (b != null) b.remote ? _composer(context, b, canSend) : _remoteOff(context, b),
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

  /// El compositor: a quién va, el campo, el micrófono y enviar, en una tarjeta del holograma. Si la PC está apagada o no hay sesión, lo dice en el
  /// campo.
  Widget _composer(BuildContext context, BridgeController b, bool canSend) {
    final c = context.colors;
    final target = _targetSession(b);
    final hint = !b.pcOnline
        ? 'La PC está apagada: no se puede enviar'
        : b.reachable.isEmpty && b.resumable.isEmpty
        ? 'Ninguna sesión de Claude a la vista: ábrela en la PC'
        : b.reachable.isEmpty
        ? 'Claude está inactivo: al enviar, la PC reanuda la sesión'
        : (b.waiting.isEmpty ? 'Claude trabaja: lo recibirá al terminar su turno' : 'Escribe un prompt para Claude');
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
              HoloTap(
                key: const Key('chat-target'),
                onTap: canSend ? () => unawaited(_pickTarget(b)) : null,
                builder: (context, pressed) => Container(
                  constraints: const BoxConstraints(maxWidth: 110),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: c.accent.withValues(alpha: pressed ? 0.22 : 0.1),
                    border: Border.all(color: c.accent.withValues(alpha: canSend ? 0.6 : 0.2)),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    target == null ? 'AUTO' : (target.project.isEmpty ? 'CLAUDE' : target.project).toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Holo.label(size: 9.5, color: canSend ? c.ink : c.dim, glow: false),
                  ),
                ),
              ),
              const SizedBox(width: 10),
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
                  onSubmitted: (_) => unawaited(_send(b)),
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
                onTap: canSend && !_sending ? () => unawaited(_send(b)) : null,
                tooltip: 'Enviar a Claude',
              ),
            ],
          ),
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
