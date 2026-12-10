import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/gesture_settings.dart';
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
import '../widgets/hack_text.dart';
import '../widgets/two_finger_sweep.dart';

/// **Notes**: tus notas, guardadas **solo en el teléfono** y agrupadas en **cápsulas** (Kyora, Ideas… y «General» para las sueltas).
///
/// - A la izquierda, las cápsulas; al tocar una, sus notas (la tocada más tarde primero) y «+» para una nueva.
/// - A la derecha, el editor: el título con sus botones (dictar, Subir / Quitar del servidor, Actualizar, Historial y Borrar), debajo de
///   los botones el índice de **páginas** (una sobre otra, solo su título: al subir la nota, cada página es una sección del `.md`) y, a su
///   izquierda, el texto de la página. Se guarda solo mientras escribes.
/// - **Subir** manda una copia `.md` al servidor; mientras está allí, ese botón es **Quitar del servidor** (la borra allí y la deja en el
///   teléfono). Si cambias la nota después de subirla sale **Actualizar** (sube la nueva y borra la anterior). Cada subida deja una versión
///   en el **historial**: se puede volver a cualquiera, borrar una o vaciarlo.
/// - El icono de servidor sale mientras la nota esté de verdad allí.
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

/// «12/06 10:05», en la hora del teléfono.
String noteWhen(DateTime t) {
  final d = t.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)} ${two(d.hour)}:${two(d.minute)}';
}

class _NotesSectionState extends State<NotesSection> {
  final _title = TextEditingController();
  final _pageTitle = TextEditingController();
  final _body = TextEditingController();
  final _titleFocus = FocusNode();
  final _pageTitleFocus = FocusNode();
  final _bodyFocus = FocusNode();
  late Note _current;
  List<NotePage> _pages = const [];
  int _page = 0;
  Timer? _saver;
  bool _busy = false;
  bool _history = false;
  int _version = 0;

  NotesController get _notes => widget.notes;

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
    _notes.server?.refresh().ignore(); // ¿siguen en el servidor las que se subieron?
    final open = _notes.openId == null ? null : _notes.byId(_notes.openId!);
    final browsing = _notes.browsing;
    _load(open ?? (browsing == null ? _notes.items.firstOrNull : _notes.notesIn(browsing).firstOrNull) ?? _notes.blank(capsule: browsing));
  }

  @override
  void dispose() {
    _dictation?.dispose();
    _saver?.cancel();
    unawaited(_flush()); // lo escrito no se pierde al salir
    _title.dispose();
    _pageTitle.dispose();
    _body.dispose();
    _titleFocus.dispose();
    _pageTitleFocus.dispose();
    _bodyFocus.dispose();
    super.dispose();
  }

  /// Dicta en el campo donde estás (el título o el título de la página si los tocaste; si no, el texto) y baja el teclado.
  Future<void> _toggleMic() async {
    final dictation = _dictation;
    if (dictation == null) return;
    final target = _titleFocus.hasFocus ? _title : (_pageTitleFocus.hasFocus ? _pageTitle : _body);
    if (!dictation.listening) FocusManager.instance.primaryFocus?.unfocus();
    await dictation.toggle(target);
  }

  void _load(Note note) {
    _current = note;
    _notes.openId = note.id;
    _title.text = note.title;
    _pages = note.pages.isEmpty ? [_notes.newPage()] : List.of(note.pages);
    _page = 0;
    _showPage();
  }

  void _showPage() {
    final page = _pages[_page];
    _pageTitle.text = page.title;
    _body.text = page.body;
  }

  void _changed() {
    _pages[_page] = _pages[_page].copyWith(title: _pageTitle.text, body: _body.text);
    _saver?.cancel();
    _saver = Timer(NotesSection.saveDelay, () => unawaited(_flush()));
    setState(() {});
  }

  /// Guarda lo escrito ahora mismo.
  Future<void> _flush() async {
    _saver?.cancel();
    final saved = await _notes.save(_current, title: _title.text, pages: List.of(_pages));
    if (saved != null) _current = saved;
  }

  Future<void> _select(Note note) async {
    await _flush();
    if (!mounted) return;
    setState(() {
      _history = false;
      _load(note);
    });
  }

  Future<void> _new() async {
    await _flush();
    if (!mounted) return;
    setState(() {
      _history = false;
      _load(_notes.blank(capsule: _notes.browsing));
    });
  }

  Future<void> _delete() async {
    final note = _notes.byId(_current.id);
    if (note == null) return setState(() => _load(_notes.blank(capsule: _notes.browsing))); // todavía sin guardar: solo se vacía
    if (!await confirmHolo(context, title: '¿Borrar «${note.label}»?', subtitle: 'Solo está en este teléfono; no se puede recuperar.')) return;
    await _notes.delete(note);
    if (!mounted) return;
    final key = _notes.browsing;
    final next = key == null ? _notes.items.firstOrNull : _notes.notesIn(key).firstOrNull;
    setState(() {
      _history = false;
      _load(next ?? _notes.blank(capsule: key));
    });
  }

  /// Subir al servidor (también si ya se subió antes y luego se quitó).
  Future<void> _upload() async {
    await _flush();
    if (!mounted) return;
    final note = _notes.byId(_current.id);
    if (note == null) return holoToast(context, 'Escribe algo antes de subirla.');
    setState(() => _busy = true);
    final error = await _notes.upload(note);
    if (!mounted) return;
    setState(() => _busy = false);
    holoToast(context, error ?? '«${note.label}» subida al servidor.');
  }

  /// Actualizar: la nota cambió después de subirla; sube la nueva y borra la anterior.
  Future<void> _update() async {
    await _flush();
    if (!mounted) return;
    final note = _notes.byId(_current.id);
    if (note == null || !note.onServer) return;
    setState(() => _busy = true);
    final error = await _notes.update(note);
    if (!mounted) return;
    setState(() => _busy = false);
    holoToast(context, error ?? '«${note.label}» actualizada en el servidor.');
  }

  Future<void> _unpublish() async {
    final note = _notes.byId(_current.id);
    if (note == null || !note.onServer) return;
    if (!await confirmHolo(context, title: '¿Quitar «${note.label}» del servidor?', subtitle: 'Se queda en este teléfono.', yes: 'Quitar')) return;
    setState(() => _busy = true);
    final error = await _notes.unpublish(note);
    if (!mounted) return;
    setState(() => _busy = false);
    holoToast(context, error ?? '«${note.label}» ya no está en el servidor.');
  }

  // ---------- las páginas ----------

  void _goPage(int i) {
    if (i == _page) return;
    _pages[_page] = _pages[_page].copyWith(title: _pageTitle.text, body: _body.text);
    setState(() {
      _page = i;
      _showPage();
    });
  }

  void _addPage() {
    _pages[_page] = _pages[_page].copyWith(title: _pageTitle.text, body: _body.text);
    _pages = [..._pages, _notes.newPage()];
    _page = _pages.length - 1;
    _showPage();
    _changed();
    _pageTitleFocus.requestFocus();
  }

  Future<void> _pageMenu(int i) async {
    if (_pages.length < 2) return;
    final name = _pages[i].title.trim().isEmpty ? 'Página ${i + 1}' : _pages[i].title.trim();
    final pick = await showHoloMenu<String>(
      context,
      title: name,
      items: const [HoloMenuItem(value: 'delete', label: 'Borrar página', glyph: HoloGlyph.trash, danger: true)],
    );
    if (pick != 'delete' || !mounted) return;
    if (!_pages[i].isEmpty && !await confirmHolo(context, title: '¿Borrar «$name»?', subtitle: 'Su texto se pierde (las versiones del historial lo conservan).')) return;
    _pages = [for (final (j, p) in _pages.indexed) if (j != i) p];
    _page = _page >= i && _page > 0 ? _page - 1 : _page;
    _page = _page.clamp(0, _pages.length - 1);
    _showPage();
    _changed();
  }

  // ---------- las cápsulas ----------

  void _openCapsule(String? key) {
    setState(() {
      _picked.clear();
      _notes.browsing = key;
      if (key != null && _notes.capsuleOf(_current) != key && _notes.byId(_current.id) != null) {
        final first = _notes.notesIn(key).firstOrNull;
        unawaited(_flush());
        _history = false;
        _load(first ?? _notes.blank(capsule: key));
      } else if (key != null && _notes.byId(_current.id) == null) {
        _current = _current.copyWith(capsuleId: key == NotesController.general ? null : key);
      }
    });
  }

  Future<void> _newCapsule() async {
    final name = await askHoloText(context, title: 'Nueva cápsula', hint: 'Nombre (Kyora, Ideas…)', confirm: 'Crear');
    if (name == null) return;
    final capsule = await _notes.addCapsule(name);
    if (capsule != null && mounted) _openCapsule(capsule.id);
  }

  Future<void> _capsuleMenu(Capsule capsule) async {
    final pick = await showHoloMenu<String>(
      context,
      title: capsule.name,
      items: const [
        HoloMenuItem(value: 'rename', label: 'Renombrar', glyph: HoloGlyph.edit),
        HoloMenuItem(value: 'delete', label: 'Borrar cápsula', glyph: HoloGlyph.trash, danger: true),
      ],
    );
    if (!mounted) return;
    if (pick == 'rename') {
      final name = await askHoloText(context, title: 'Renombrar cápsula', initial: capsule.name, confirm: 'Guardar');
      if (name != null) await _notes.renameCapsule(capsule.id, name);
    } else if (pick == 'delete') {
      if (!await confirmHolo(context, title: '¿Borrar la cápsula «${capsule.name}»?', subtitle: 'Sus notas pasan a General; no se borra ninguna.')) return;
      await _notes.deleteCapsule(capsule.id);
    }
  }

  Future<void> _moveNote() async {
    await _flush();
    if (!mounted) return;
    final note = _notes.byId(_current.id);
    if (note == null) return holoToast(context, 'Escribe algo antes de moverla.');
    final here = _notes.capsuleOf(note);
    final pick = await showHoloMenu<String>(
      context,
      title: 'Mover a…',
      subtitle: note.label,
      items: [
        HoloMenuItem(value: NotesController.general, label: 'General', glyph: HoloGlyph.folder, selected: here == NotesController.general),
        for (final c in _notes.capsules) HoloMenuItem(value: c.id, label: c.name, glyph: HoloGlyph.folder, selected: here == c.id),
      ],
    );
    if (pick == null || pick == here || !mounted) return;
    await _notes.move(note, pick);
    _current = _notes.byId(note.id) ?? _current;
    if (mounted && _notes.browsing != null) setState(() => _notes.browsing = pick);
  }

  // ---------- el historial ----------

  Future<void> _openHistory() async {
    await _flush();
    if (!mounted) return;
    setState(() {
      _history = !_history;
      _version = 0;
    });
  }

  Future<void> _restore(NoteVersion version) async {
    final note = _notes.byId(_current.id);
    if (note == null) return;
    final restored = await _notes.restore(note, version);
    if (restored == null || !mounted) return;
    setState(() {
      _history = false;
      _load(restored);
    });
    holoToast(context, 'Versión del ${noteWhen(version.at)} restaurada.');
  }

  /// Borra la versión [shown] (contada como se ve: la más nueva primero).
  Future<void> _deleteVersion(int shown) async {
    final note = _notes.byId(_current.id);
    if (note == null || shown >= note.versions.length) return;
    final index = note.versions.length - 1 - shown;
    final version = note.versions[index];
    if (!await confirmHolo(context, title: '¿Borrar la versión del ${noteWhen(version.at)}?', subtitle: 'La nota tal como está ahora no cambia.')) return;
    await _notes.deleteVersion(note, index);
    if (!mounted) return;
    setState(() {}); // la vista se queda en la misma posición (o en la última, si era la última)
  }

  Future<void> _clearHistory() async {
    final note = _notes.byId(_current.id);
    if (note == null || note.versions.isEmpty) return;
    if (!await confirmHolo(
      context,
      title: '¿Borrar todo el historial de «${note.label}»?',
      subtitle: '${note.versions.length} versión${note.versions.length == 1 ? '' : 'es'}. La nota y lo que haya en el servidor no cambian.',
    )) {
      return;
    }
    await _notes.clearHistory(note);
    if (mounted) setState(() => _version = 0);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _notes,
      builder: (context, _) {
        final panel = _history ? _historyView(context) : _editor(context);
        return Padding(
          key: const Key('notes-section'),
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(width: 240, child: _notes.browsing == null ? _capsuleList(context) : _noteList(context, _notes.browsing!)),
              const SizedBox(width: 16),
              Expanded(
                child: HoloPanel(glow: false, radius: 14, padding: const EdgeInsets.fromLTRB(16, 8, 12, 8), child: panel),
              ),
            ],
          ),
        );
      },
    );
  }

  // ---------- la izquierda ----------

  Widget _capsuleList(BuildContext context) {
    final c = context.colors;
    final all = [(NotesController.general, 'General', null as Capsule?), for (final cap in _notes.capsules) (cap.id, cap.name, cap)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            HoloIcon(HoloGlyph.notes, size: 20, color: c.accent),
            const SizedBox(width: 10),
            HackText('NOTES', style: Holo.label(size: 14, color: c.ink)),
            const SizedBox(width: 10),
            Text('${_notes.items.length}', key: const Key('notes-count'), style: Holo.mono(size: 12, color: c.dim)),
            const Spacer(),
            HoloIconButton(key: const Key('capsule-new'), size: 38, icon: HoloIcon(HoloGlyph.plus, size: 20, color: c.ink), onTap: () => unawaited(_newCapsule()), tooltip: 'Nueva cápsula'),
          ],
        ),
        const SizedBox(height: 6),
        Expanded(
          child: ListView.separated(
            itemCount: all.length,
            separatorBuilder: (_, _) => const SizedBox(height: 6),
            itemBuilder: (context, i) {
              final (key, name, capsule) = all[i];
              final count = _notes.notesIn(key).length;
              return HoloTap(
                key: Key('capsule-$key'),
                onTap: () => _openCapsule(key),
                onLongPress: capsule == null || !GestureScope.of(context).isOn(Gesture.noteHold) ? null : () => unawaited(_capsuleMenu(capsule)),
                builder: (context, pressed) => HoloPanel(
                  active: pressed,
                  glow: false,
                  radius: 10,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Row(
                    children: [
                      HoloIcon(HoloGlyph.folder, size: 18, color: capsule == null ? c.dim : c.accent),
                      const SizedBox(width: 10),
                      Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.text(size: 14, weight: FontWeight.w600))),
                      Text('$count', style: Holo.mono(size: 12, color: c.dim)),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  /// Las notas elegidas con dos dedos (o tocándolas mientras se elige).
  final Set<String> _picked = {};

  void _togglePick(Note note) {
    setState(() {
      if (!_picked.remove(note.id)) _picked.add(note.id);
    });
  }

  void _sweepPick(Note note) {
    if (_picked.contains(note.id)) return;
    setState(() => _picked.add(note.id));
  }

  /// Mueve las elegidas a una cápsula (o a General).
  Future<void> _movePicked(List<Note> notes) async {
    final here = notes.map(_notes.capsuleOf).toSet();
    final pick = await showHoloMenu<String>(
      context,
      title: 'Mover a…',
      subtitle: '${notes.length} ${notes.length == 1 ? 'nota' : 'notas'}',
      items: [
        HoloMenuItem(value: NotesController.general, label: 'General', glyph: HoloGlyph.folder, selected: here.length == 1 && here.first == NotesController.general),
        for (final c in _notes.capsules) HoloMenuItem(value: c.id, label: c.name, glyph: HoloGlyph.folder, selected: here.length == 1 && here.first == c.id),
      ],
    );
    if (pick == null || !mounted) return;
    for (final note in notes) {
      await _notes.move(note, pick);
    }
    if (!mounted) return;
    setState(() {
      _picked.clear();
      final current = _notes.byId(_current.id);
      if (current != null) _current = current;
    });
  }

  /// Borra las elegidas (con confirmación). Si estaba abierta la que se borra, se abre la siguiente.
  Future<void> _deletePicked(List<Note> notes) async {
    final sure = await confirmHolo(context, title: '¿Borrar ${notes.length == 1 ? '«${notes.single.label}»' : '${notes.length} notas'}?', subtitle: 'Solo están en este teléfono; no se puede recuperar.');
    if (!sure || !mounted) return;
    for (final note in notes) {
      await _notes.delete(note);
    }
    if (!mounted) return;
    final key = _notes.browsing;
    final next = key == null ? _notes.items.firstOrNull : _notes.notesIn(key).firstOrNull;
    setState(() {
      _picked.clear();
      _history = false;
      if (_notes.byId(_current.id) == null) _load(next ?? _notes.blank(capsule: key));
    });
  }

  Widget _pickBar(BuildContext context, List<Note> picked) {
    final c = context.colors;
    return Row(
      key: const Key('notes-pick-bar'),
      children: [
        Expanded(child: Text('${picked.length} ELEGIDAS', key: const Key('notes-pick-count'), maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.label(size: 13, color: c.accent))),
        HoloIconButton(key: const Key('notes-pick-move'), size: 34, icon: HoloIcon(HoloGlyph.folder, size: 16, color: c.ink), onTap: () => unawaited(_movePicked(picked)), tooltip: 'Mover a una cápsula'),
        const SizedBox(width: 6),
        HoloIconButton(key: const Key('notes-pick-delete'), size: 34, icon: HoloIcon(HoloGlyph.trash, size: 16, color: c.warn), onTap: () => unawaited(_deletePicked(picked)), tooltip: 'Borrar'),
        const SizedBox(width: 6),
        HoloIconButton(key: const Key('notes-pick-cancel'), size: 34, icon: HoloIcon(HoloGlyph.close, size: 16, color: c.ink), onTap: () => setState(_picked.clear), tooltip: 'Dejar de elegir'),
      ],
    );
  }

  Widget _noteList(BuildContext context, String key) {
    final c = context.colors;
    final items = _notes.notesIn(key);
    final picked = [for (final n in items) if (_picked.contains(n.id)) n];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (picked.isNotEmpty) _pickBar(context, picked) else Row(
          children: [
            HoloIconButton(key: const Key('capsule-back'), size: 34, icon: HoloIcon(HoloGlyph.back, size: 15, color: c.ink), onTap: () => _openCapsule(null), tooltip: 'Cápsulas'),
            const SizedBox(width: 8),
            Expanded(
              child: HackText(_notes.capsuleName(key).toUpperCase(), key: const Key('capsule-name'), maxLines: 1, style: Holo.label(size: 13, color: c.ink)),
            ),
            Text('${items.length}', key: const Key('notes-count'), style: Holo.mono(size: 12, color: c.dim)),
            const SizedBox(width: 6),
            HoloIconButton(key: const Key('note-new'), size: 38, icon: HoloIcon(HoloGlyph.plus, size: 20, color: c.ink), onTap: _new, tooltip: 'Nueva nota'),
          ],
        ),
        const SizedBox(height: 6),
        Expanded(
          child: items.isEmpty
              ? Center(child: Text('SIN NOTAS', style: Holo.label(size: 11, color: c.dim, glow: false)))
              : TwoFingerSweep(
                  enabled: GestureScope.of(context).isOn(Gesture.notesMultiSelect),
                  onSweep: (i) => _sweepPick(items[i]),
                  child: ListView.separated(
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (context, i) {
                    final note = items[i];
                    final selected = note.id == _current.id;
                    final isPicked = _picked.contains(note.id);
                    return SweepRow(index: i, child: HoloTap(
                      key: Key('note-${note.id}'),
                      onTap: _picked.isNotEmpty ? () => _togglePick(note) : () => unawaited(_select(note)),
                      builder: (context, pressed) => HoloPanel(
                        active: selected || pressed || isPicked,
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
                                  Text(
                                    '${noteWhen(note.updatedAt)}${note.pages.length > 1 ? '   ${note.pages.length} págs.' : ''}',
                                    style: Holo.mono(size: 10.5, color: c.dim),
                                  ),
                                ],
                              ),
                            ),
                            if (note.onServer) HoloIcon(HoloGlyph.server, key: Key('note-server-${note.id}'), size: 16, color: c.accent),
                          ],
                        ),
                      ),
                    ));
                  },
                ),
                ),
        ),
      ],
    );
  }

  // ---------- el editor ----------

  /// Las páginas de la nota, en vertical bajo los botones: una sobre otra, solo su título (la abierta, encendida) y «+ PÁGINA» al final.
  /// Mantener una la borra.
  Widget _pageIndex(BuildContext context) {
    final c = context.colors;
    return ListView(
      key: const Key('note-pages'),
      padding: EdgeInsets.zero,
      children: [
        for (final (i, p) in _pages.indexed)
          HoloTap(
            key: Key('note-page-$i'),
            onTap: () => _goPage(i),
            onLongPress: GestureScope.of(context).isOn(Gesture.noteHold) ? () => unawaited(_pageMenu(i)) : null,
            builder: (context, pressed) {
              final open = i == _page;
              return Container(
                padding: const EdgeInsets.fromLTRB(2, 4, 8, 4),
                decoration: BoxDecoration(
                  border: Border(right: BorderSide(color: c.accent.withValues(alpha: open ? 0.95 : 0.18), width: open ? 2 : 1)),
                ),
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: p.title.trim().isEmpty ? 'Página ${i + 1}' : p.title.trim()),
                      TextSpan(text: '  ${i + 1}', style: Holo.mono(size: 10, color: c.dim)),
                    ],
                  ),
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Holo.text(size: 12.5, color: open ? c.accent : (pressed ? c.ink : c.dim), weight: open ? FontWeight.w700 : FontWeight.w500),
                ),
              );
            },
          ),
        HoloTap(
          key: const Key('note-page-add'),
          onTap: _addPage,
          builder: (context, pressed) => Padding(
            padding: const EdgeInsets.fromLTRB(2, 6, 9, 4),
            child: Text('+ PÁGINA', textAlign: TextAlign.right, style: Holo.label(size: 10, color: pressed ? c.accent : c.dim, glow: false)),
          ),
        ),
      ],
    );
  }

  Widget _capsuleChip(BuildContext context, Note? stored) {
    final c = context.colors;
    return HoloTap(
      key: const Key('note-capsule'),
      onTap: () => unawaited(_moveNote()),
      builder: (context, pressed) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            HoloIcon(HoloGlyph.folder, size: 12, color: pressed ? c.accent : c.dim, glow: false),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                _notes.capsuleName(stored == null ? (_notes.browsing ?? _notes.capsuleOf(_current)) : _notes.capsuleOf(stored)).toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Holo.label(size: 10, color: pressed ? c.accent : c.dim, glow: false),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _editor(BuildContext context) {
    final c = context.colors;
    final stored = _notes.byId(_current.id);
    final listening = _dictation?.listening ?? false;
    final onServer = stored?.onServer ?? false;
    final status = listening
        ? 'ESCUCHANDO…'
        : stored == null
        ? 'LOCAL - SIN GUARDAR'
        : onServer
        ? (stored.uploadedCurrent ? 'EN EL SERVIDOR - ${noteWhen(stored.uploadedAt!)}' : 'EN EL SERVIDOR - CAMBIÓ DESPUÉS DE SUBIRLA')
        : stored.uploadedOnce
        ? 'LOCAL - YA NO ESTÁ EN EL SERVIDOR'
        : 'LOCAL - SOLO EN ESTE TELÉFONO';
    const toolSize = 32.0;
    Widget tool(String key, HoloGlyph glyph, String tip, VoidCallback? onTap, {bool active = false, bool danger = false}) => Padding(
      padding: const EdgeInsets.only(left: 4),
      child: HoloIconButton(
        key: Key(key),
        size: toolSize,
        ring: active,
        active: active,
        icon: HoloIcon(glyph, size: toolSize / 2, color: onTap == null ? c.dim : (danger ? c.warn : (active ? c.accent : c.ink))),
        onTap: onTap,
        tooltip: tip,
      ),
    );
    final tools = [
      if (widget.speech != null) tool('note-mic', HoloGlyph.mic, listening ? 'Parar' : 'Dictar', () => unawaited(_toggleMic()), active: listening),
      // Subir; mientras está en el servidor, Quitar del servidor
      tool(
        'note-upload',
        onServer ? HoloGlyph.serverOff : HoloGlyph.upload,
        _busy ? 'Un momento…' : (onServer ? 'Quitar del servidor' : 'Subir al servidor'),
        _busy ? null : () => unawaited(onServer ? _unpublish() : _upload()),
      ),
      if (onServer && !stored!.uploadedCurrent) tool('note-update', HoloGlyph.refresh, 'Actualizar en el servidor', _busy ? null : () => unawaited(_update())),
      tool('note-history', HoloGlyph.history, 'Historial', () => unawaited(_openHistory())),
      tool('note-delete', HoloGlyph.trash, 'Borrar nota', () => unawaited(_delete()), danger: true),
    ];
    final serverMark = Padding(
      padding: const EdgeInsets.only(left: 6, right: 2),
      child: Tooltip(message: 'Está en el servidor', child: HoloIcon(HoloGlyph.server, key: const Key('note-on-server'), size: 16, color: c.accent)),
    );
    final title = TextField(
      key: const Key('note-title'),
      controller: _title,
      focusNode: _titleFocus,
      onChanged: (_) => _changed(),
      textCapitalization: TextCapitalization.sentences,
      style: Holo.text(size: 18, weight: FontWeight.w700),
      decoration: _bare('Título', Holo.text(size: 18, weight: FontWeight.w700, color: c.dim)),
    );
    // la página abierta: su título y su texto
    final page = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('note-page-title'),
          controller: _pageTitle,
          focusNode: _pageTitleFocus,
          onChanged: (_) => _changed(),
          textCapitalization: TextCapitalization.sentences,
          style: Holo.label(size: 12, color: c.accent, glow: false),
          decoration: _bare('TÍTULO DE LA PÁGINA ${_page + 1}', Holo.label(size: 12, color: c.dim, glow: false)),
        ),
        const SizedBox(height: 4),
        Container(height: 1, color: c.accent.withValues(alpha: 0.2)),
        const SizedBox(height: 6),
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
            decoration: _bare('Escribe tu nota…', Holo.text(size: 15, color: c.dim)),
          ),
        ),
      ],
    );
    // el texto a la izquierda; las páginas a la derecha, justo debajo de los botones
    final content = Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: page),
        const SizedBox(width: 14),
        SizedBox(width: 150, child: _pageIndex(context)),
      ],
    );
    final statusText = Text(status, key: const Key('note-status'), maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.label(size: 10, color: c.dim, glow: false));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // el título y, a su derecha, lo que se hace con la nota
        Row(children: [Expanded(child: title), if (onServer) serverMark, ...tools]),
        const SizedBox(height: 8),
        Expanded(child: content),
        const SizedBox(height: 6),
        Row(children: [Expanded(child: statusText), _capsuleChip(context, stored)]),
      ],
    );
  }

  // ---------- el historial ----------

  Widget _historyView(BuildContext context) {
    final c = context.colors;
    final stored = _notes.byId(_current.id);
    final versions = (stored?.versions ?? const <NoteVersion>[]).reversed.toList();
    final at = versions.isEmpty ? 0 : _version.clamp(0, versions.length - 1);
    final shown = versions.isEmpty ? null : versions[at];
    final list = ListView.separated(
      itemCount: versions.length,
      separatorBuilder: (_, _) => const SizedBox(height: 4),
      itemBuilder: (context, i) {
        final v = versions[i];
        return HoloTap(
          key: Key('note-version-$i'),
          onTap: () => setState(() => _version = i),
          onLongPress: GestureScope.of(context).isOn(Gesture.noteHold) ? () => unawaited(_deleteVersion(i)) : null,
          builder: (context, pressed) => HoloPanel(
            active: i == at || pressed,
            glow: false,
            radius: 8,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              children: [
                HoloIcon(v.uploaded ? HoloGlyph.server : HoloGlyph.refresh, size: 14, color: v.uploaded ? c.accent : c.dim, glow: false),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(noteWhen(v.at), style: Holo.mono(size: 11.5, color: c.ink, weight: FontWeight.w700)),
                      Text(
                        '${v.uploaded ? 'subida' : 'guardada'} · ${v.pages.length} pág${v.pages.length == 1 ? '' : 's'}.',
                        style: Holo.text(size: 11, color: c.dim),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    Widget preview() => Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(border: Border.all(color: c.accent.withValues(alpha: 0.25)), borderRadius: BorderRadius.circular(8)),
      child: SingleChildScrollView(
        child: Text(
          Note(id: '', title: shown!.title, pages: shown.pages, createdAt: shown.at, updatedAt: shown.at).fileText,
          key: const Key('note-version-text'),
          style: Holo.text(size: 13, color: c.ink),
        ),
      ),
    );
    Widget actions() => Wrap(
      alignment: WrapAlignment.end,
      spacing: 8,
      runSpacing: 6,
      children: [
        HoloTextButton(key: const Key('note-version-delete'), label: 'Borrar versión', glyph: HoloGlyph.trash, danger: true, onTap: () => unawaited(_deleteVersion(at))),
        HoloTextButton(key: const Key('note-version-restore'), label: 'Restaurar esta versión', glyph: HoloGlyph.history, primary: true, onTap: () => unawaited(_restore(shown!))),
      ],
    );
    return Column(
      key: const Key('note-history-view'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            HoloIcon(HoloGlyph.history, size: 18, color: c.accent),
            const SizedBox(width: 8),
            HackText('HISTORIAL', style: Holo.label(size: 13, color: c.ink)),
            const SizedBox(width: 10),
            Expanded(child: Text(stored?.label ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.text(size: 13, color: c.dim))),
            if (versions.isNotEmpty)
              HoloIconButton(
                key: const Key('note-history-clear'),
                size: 32,
                icon: HoloIcon(HoloGlyph.trash, size: 15, color: c.warn),
                onTap: () => unawaited(_clearHistory()),
                tooltip: 'Borrar historial',
              ),
            const SizedBox(width: 4),
            HoloIconButton(key: const Key('note-history-close'), size: 32, icon: HoloIcon(HoloGlyph.close, size: 14, color: c.ink), onTap: () => setState(() => _history = false), tooltip: 'Cerrar'),
          ],
        ),
        const SizedBox(height: 6),
        Expanded(
          child: versions.isEmpty
              ? Center(
                  child: Text(
                    'SIN VERSIONES\nSE GUARDAN AL SUBIR O ACTUALIZAR',
                    textAlign: TextAlign.center,
                    style: Holo.label(size: 10.5, color: c.dim, glow: false),
                  ),
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(width: 200, child: list),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: preview()),
                          const SizedBox(height: 6),
                          actions(),
                        ],
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}

/// Un campo sin recuadro (solo se ve el texto).
InputDecoration _bare(String hint, TextStyle style) => InputDecoration.collapsed(hintText: hint, hintStyle: style).copyWith(
  enabledBorder: InputBorder.none,
  focusedBorder: InputBorder.none,
  filled: false,
);
