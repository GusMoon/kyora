import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/speech_input.dart';
import '../../models/note.dart';
import '../../state/dictation.dart';
import '../../state/notes_controller.dart';
import '../../theme.dart';
import '../holo/holo.dart';
import '../holo/holo_icons.dart';
import '../holo/holo_menu.dart';
import '../holo/holo_panel.dart';
import '../server/file_navigator.dart' show confirmHolo;

/// **Notes**: tus notas, guardadas **solo en el teléfono**. A la izquierda la lista (la tocada más tarde primero) y «+» para una nueva; a la
/// derecha el editor (título y texto), que se guarda solo mientras escribes. «Subir al servidor» manda una copia de la nota al servidor como
/// un archivo `.md` (la nota sigue siendo local; si la cambias después, se puede volver a subir).
class NotesSection extends StatefulWidget {
  const NotesSection({super.key, required this.notes, this.speech, this.now});

  final NotesController notes;

  /// De dónde sale el dictado (el micrófono). Sin él no hay botón de micrófono.
  final SpeechInput? speech;
  final DateTime Function()? now;

  /// Lo que se espera sin escribir antes de guardar.
  static const saveDelay = Duration(milliseconds: 500);

  @override
  State<NotesSection> createState() => _NotesSectionState();
}

class _NotesSectionState extends State<NotesSection> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  late Note _current = widget.notes.blank();
  final _titleFocus = FocusNode();
  final _bodyFocus = FocusNode();
  Timer? _saver;
  bool _uploading = false;

  late final Dictation? _dictation = widget.speech == null
      ? null
      : Dictation(
          widget.speech!,
          onChange: ({required text}) {
            if (!mounted) return;
            if (text) {
              _changed();
            } else {
              setState(() {});
            }
          },
          onMessage: (message) {
            if (mounted) holoToast(context, message);
          },
        );

  @override
  void initState() {
    super.initState();
    final first = widget.notes.items.firstOrNull;
    if (first != null) _load(first);
  }

  @override
  void dispose() {
    _dictation?.dispose();
    _saver?.cancel();
    unawaited(_flush()); // lo escrito no se pierde al salir
    _title.dispose();
    _body.dispose();
    _titleFocus.dispose();
    _bodyFocus.dispose();
    super.dispose();
  }

  /// Dicta en el campo donde estás (el título si lo tocaste; si no, el texto) y baja el teclado.
  Future<void> _toggleMic() async {
    final dictation = _dictation;
    if (dictation == null) return;
    final target = _titleFocus.hasFocus ? _title : _body;
    if (!dictation.listening) FocusManager.instance.primaryFocus?.unfocus();
    await dictation.toggle(target);
  }

  void _load(Note note) {
    _current = note;
    _title.text = note.title;
    _body.text = note.body;
  }

  void _changed() {
    _saver?.cancel();
    _saver = Timer(NotesSection.saveDelay, () => unawaited(_flush()));
    setState(() {});
  }

  /// Guarda lo escrito ahora mismo.
  Future<void> _flush() async {
    _saver?.cancel();
    final saved = await widget.notes.save(_current, title: _title.text, body: _body.text);
    if (saved != null) _current = saved;
  }

  Future<void> _select(Note note) async {
    await _flush();
    if (!mounted) return;
    setState(() => _load(note));
  }

  Future<void> _new() async {
    await _flush();
    if (!mounted) return;
    setState(() => _load(widget.notes.blank()));
  }

  Future<void> _delete() async {
    final note = widget.notes.byId(_current.id);
    if (note == null) return setState(() => _load(widget.notes.blank())); // todavía sin guardar: solo se vacía
    if (!await confirmHolo(context, title: '¿Borrar «${note.label}»?', subtitle: 'Solo está en este teléfono; no se puede recuperar.')) return;
    await widget.notes.delete(note);
    if (!mounted) return;
    final next = widget.notes.items.firstOrNull;
    setState(() => _load(next ?? widget.notes.blank()));
  }

  Future<void> _upload() async {
    await _flush();
    if (!mounted) return;
    final note = widget.notes.byId(_current.id);
    if (note == null) return holoToast(context, 'Escribe algo antes de subirla.');
    setState(() => _uploading = true);
    final error = await widget.notes.upload(note);
    if (!mounted) return;
    setState(() => _uploading = false);
    holoToast(context, error ?? '«${note.label}» subida al servidor.');
  }

  String _when(DateTime t) {
    final d = t.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)} ${two(d.hour)}:${two(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListenableBuilder(
      listenable: widget.notes,
      builder: (context, _) {
        final items = widget.notes.items;
        final stored = widget.notes.byId(_current.id);
        final listening = _dictation?.listening ?? false;
        final status = listening
            ? 'ESCUCHANDO…'
            : stored == null
            ? 'LOCAL · SIN GUARDAR'
            : stored.uploadedAt == null
            ? 'LOCAL · SOLO EN ESTE TELÉFONO'
            : stored.uploadedCurrent
            ? 'SUBIDA AL SERVIDOR · ${_when(stored.uploadedAt!)}'
            : 'LOCAL · CAMBIÓ DESPUÉS DE SUBIRLA';
        return Padding(
          key: const Key('notes-section'),
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 240,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        HoloIcon(HoloGlyph.notes, size: 20, color: c.accent),
                        const SizedBox(width: 10),
                        Text('NOTES', style: Holo.label(size: 14, color: c.ink)),
                        const SizedBox(width: 10),
                        Text('${items.length}', key: const Key('notes-count'), style: Holo.mono(size: 12, color: c.dim)),
                        const Spacer(),
                        HoloIconButton(key: const Key('note-new'), size: 38, icon: HoloIcon(HoloGlyph.plus, size: 20, color: c.ink), onTap: _new, tooltip: 'Nueva nota'),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Expanded(
                      child: items.isEmpty
                          ? Center(child: Text('SIN NOTAS', style: Holo.label(size: 11, color: c.dim, glow: false)))
                          : ListView.separated(
                              itemCount: items.length,
                              separatorBuilder: (_, _) => const SizedBox(height: 6),
                              itemBuilder: (context, i) {
                                final note = items[i];
                                final selected = note.id == _current.id;
                                return HoloTap(
                                  key: Key('note-${note.id}'),
                                  onTap: () => unawaited(_select(note)),
                                  builder: (context, pressed) => HoloPanel(
                                    active: selected || pressed,
                                    glow: false,
                                    radius: 10,
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(note.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.text(size: 14, weight: FontWeight.w600)),
                                              const SizedBox(height: 2),
                                              Text(_when(note.updatedAt), style: Holo.mono(size: 10.5, color: c.dim)),
                                            ],
                                          ),
                                        ),
                                        if (note.uploadedCurrent) HoloIcon(HoloGlyph.cloud, size: 16, color: c.accent),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: HoloPanel(
                  glow: false,
                  radius: 14,
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        key: const Key('note-title'),
                        controller: _title,
                        focusNode: _titleFocus,
                        onChanged: (_) => _changed(),
                        textCapitalization: TextCapitalization.sentences,
                        style: Holo.text(size: 18, weight: FontWeight.w700),
                        decoration: InputDecoration.collapsed(hintText: 'Título', hintStyle: Holo.text(size: 18, weight: FontWeight.w700, color: c.dim)),
                      ),
                      const SizedBox(height: 6),
                      Container(height: 1, color: c.accent.withValues(alpha: 0.2)),
                      const SizedBox(height: 8),
                      Expanded(
                        child: TextField(
                          key: const Key('note-body'),
                          controller: _body,
                          focusNode: _bodyFocus,
                          onChanged: (_) => _changed(),
                          expands: true,
                          maxLines: null,
                          minLines: null,
                          textAlignVertical: TextAlignVertical.top,
                          textCapitalization: TextCapitalization.sentences,
                          keyboardType: TextInputType.multiline,
                          style: Holo.text(size: 15),
                          decoration: InputDecoration.collapsed(hintText: 'Escribe tu nota…', hintStyle: Holo.text(size: 15, color: c.dim)),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(child: Text(status, key: const Key('note-status'), maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.label(size: 10, color: c.dim, glow: false))),
                          if (widget.speech != null) ...[
                            HoloIconButton(
                              key: const Key('note-mic'),
                              size: 38,
                              ring: true,
                              active: listening,
                              icon: HoloIcon(HoloGlyph.audio, size: 18, color: listening ? c.accent : c.ink),
                              onTap: () => unawaited(_toggleMic()),
                              tooltip: listening ? 'Parar' : 'Dictar',
                            ),
                            const SizedBox(width: 8),
                          ],
                          if (widget.notes.canUpload)
                            HoloTextButton(
                              key: const Key('note-upload'),
                              label: _uploading ? 'Subiendo…' : (stored?.uploadedAt == null ? 'Subir al servidor' : 'Subir otra vez'),
                              glyph: HoloGlyph.upload,
                              primary: true,
                              onTap: _uploading ? null : () => unawaited(_upload()),
                            ),
                          const SizedBox(width: 8),
                          HoloTextButton(key: const Key('note-delete'), label: 'Borrar', glyph: HoloGlyph.trash, danger: true, onTap: () => unawaited(_delete())),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
