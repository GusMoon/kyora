import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/data/note_store.dart';
import 'package:kyora_mobile/KYORA/data/speech_input.dart';
import 'package:kyora_mobile/KYORA/models/note.dart';
import 'package:kyora_mobile/KYORA/state/notes_controller.dart';
import 'package:kyora_mobile/KYORA/theme.dart';
import 'package:kyora_mobile/KYORA/ui/notes/notes_section.dart';

import 'sections.dart';

/// El servidor de mentira de las notas: guarda lo subido por id, lo borra y avisa al cambiar.
class FakeNoteServer extends ChangeNotifier implements NoteServer {
  final Map<String, String> files = {};
  final List<({String name, String mime, String text})> uploads = [];
  final List<String> removed = [];
  String? uploadError;
  String? removeError;
  bool known = true;
  int _n = 0;

  @override
  Future<({String? error, String? id})> upload({required String name, required String mime, required Uint8List bytes}) async {
    final e = uploadError;
    if (e != null) return (error: e, id: null);
    final id = 'chat:f${++_n}';
    final text = utf8.decode(bytes);
    files[id] = text;
    uploads.add((name: name, mime: mime, text: text));
    notifyListeners();
    return (error: null, id: id);
  }

  @override
  Future<String?> remove(String id) async {
    final e = removeError;
    if (e != null) return e;
    files.remove(id);
    removed.add(id);
    notifyListeners();
    return null;
  }

  @override
  Set<String>? get ids => known ? files.keys.toSet() : null;

  @override
  Future<void> refresh() async => notifyListeners();

  /// Alguien lo borró desde fuera (en el Server).
  void lose(String id) {
    files.remove(id);
    notifyListeners();
  }
}

/// Un dictado que no termina nunca solo (como Android al cancelar): solo se para con el botón.
class _EndlessSpeech extends FakeSpeechInput {
  final StreamController<SpeechEvent> events = StreamController<SpeechEvent>();

  @override
  Stream<SpeechEvent> listen({bool offline = false}) {
    listens++;
    return events.stream;
  }
}

void main() {
  late MemoryNoteStore store;
  late FakeNoteServer server;
  var clock = DateTime.utc(2026, 12, 6, 10);
  var ids = 0;

  NotesController make({bool withServer = true}) => NotesController(
    store,
    now: () => clock = clock.add(const Duration(seconds: 1)),
    newId: () => 'n${++ids}',
    server: withServer ? server : null,
  );

  setUp(() {
    store = MemoryNoteStore();
    server = FakeNoteServer();
    ids = 0;
    clock = DateTime.utc(2026, 12, 6, 10);
  });

  group('Note (datos)', () {
    test('una nota de antes (solo body) se lee con una página; ida y vuelta con páginas, cápsula, servidor y versiones', () {
      final old = Note.fromJson({'id': 'a', 'title': 'Vieja', 'body': 'texto', 'created_at': '2026-12-01T00:00:00.000Z', 'updated_at': '2026-12-01T00:00:00.000Z'});
      expect(old.pages.map((p) => (p.title, p.body)), [('', 'texto')]);
      expect((old.capsuleId, old.serverFileId, old.versions.length, old.body), (null, null, 0, 'texto'));
      final note = old.copyWith(
        pages: const [NotePage(id: 'p1', title: 'Intro', body: 'uno'), NotePage(id: 'p2', title: '', body: 'dos')],
        capsuleId: 'c1',
        serverFileId: 'chat:x',
        versions: [NoteVersion(at: DateTime.utc(2026, 12, 2), title: 'V', pages: const [NotePage(id: 'p1', body: 'v')], uploaded: true)],
      );
      final back = Note.fromJson(jsonDecode(jsonEncode(note.toJson())) as Map<String, Object?>);
      expect(back.pages, note.pages);
      expect((back.capsuleId, back.serverFileId, back.versions.single.uploaded, back.versions.single.pages.single.body), ('c1', 'chat:x', true, 'v'));
    });

    test('el .md: una página sin título es el texto tal cual; con varias, cada una es una sección ##', () {
      Note of(List<NotePage> pages) => Note(id: 'a', title: 'Plan', pages: pages, createdAt: DateTime.utc(2026), updatedAt: DateTime.utc(2026));
      expect(of(const [NotePage(id: '1', body: 'hola')]).fileText, '# Plan\n\nhola');
      expect(
        of(const [NotePage(id: '1', title: 'Intro', body: 'uno'), NotePage(id: '2', body: 'dos'), NotePage(id: '3')]).fileText,
        '# Plan\n\n## Intro\n\nuno\n\n## Página 2\n\ndos',
      );
    });
  });

  group('NotesController', () {
    test('una nota vacía no se guarda; con texto sí, y la última tocada va primero', () async {
      final notes = make();
      await notes.start();
      expect(await notes.save(notes.blank(), title: '  ', body: ''), isNull);
      expect(notes.items, isEmpty);
      final a = await notes.save(notes.blank(), title: 'Compras', body: 'leche');
      final b = await notes.save(notes.blank(), title: '', body: 'idea suelta\nmás texto');
      expect(notes.items.map((n) => n.label), ['idea suelta', 'Compras']);
      await notes.save(a!, title: 'Compras', body: 'leche y pan');
      expect(notes.items.map((n) => n.id), [a.id, b!.id]);
      expect((await store.load()).length, 2); // quedó en el teléfono
    });

    test('vaciar una nota que ya existía la borra; borrar la quita del almacén', () async {
      final notes = make();
      await notes.start();
      final a = (await notes.save(notes.blank(), title: 'A', body: 'x'))!;
      final b = (await notes.save(notes.blank(), title: 'B', body: 'y'))!;
      expect(await notes.save(a, title: '', body: ''), isNull);
      expect(notes.byId(a.id), isNull);
      await notes.delete(b);
      expect(notes.items, isEmpty);
      expect(await store.load(), isEmpty);
    });

    test('subir manda un .md, apunta su archivo y deja una versión subida', () async {
      final notes = make();
      await notes.start();
      final note = (await notes.save(notes.blank(), title: 'Plan: Kyora/2', body: 'hola'))!;
      expect(await notes.upload(note), isNull);
      expect(server.uploads.single.name, 'Plan Kyora2.md');
      expect(server.uploads.single.mime, 'text/markdown');
      expect(server.uploads.single.text, '# Plan: Kyora/2\n\nhola');
      final up = notes.byId(note.id)!;
      expect((up.onServer, up.uploadedOnce, up.uploadedCurrent, up.versions.single.uploaded), (true, true, true, true));
      await notes.save(note, title: 'Plan: Kyora/2', body: 'hola otra vez');
      expect(notes.byId(note.id)!.uploadedCurrent, isFalse);
    });

    test('actualizar en el servidor sube la nueva y borra la anterior; fuera del servidor solo guarda la versión', () async {
      final notes = make();
      await notes.start();
      var note = (await notes.save(notes.blank(), title: 'A', body: 'uno'))!;
      await notes.upload(note);
      final first = notes.byId(note.id)!.serverFileId!;
      note = (await notes.save(note, title: 'A', body: 'dos'))!;
      expect(await notes.update(note), isNull);
      note = notes.byId(note.id)!;
      expect(server.removed, [first]);
      expect(server.files.keys, [note.serverFileId]);
      expect(server.files.values.single, '# A\n\ndos');
      expect(note.versions.map((v) => (v.pages.single.body, v.uploaded)), [('uno', true), ('dos', true)]);
      // quitarla del servidor: sigue en el teléfono; actualizar ya solo guarda versiones
      expect(await notes.unpublish(note), isNull);
      note = notes.byId(note.id)!;
      expect((note.onServer, note.uploadedOnce, server.files.isEmpty), (false, true, true));
      note = (await notes.save(note, title: 'A', body: 'tres'))!;
      expect(await notes.update(note), isNull);
      expect(server.uploads.length, 2, reason: 'no se volvió a subir');
      expect(notes.byId(note.id)!.versions.last.uploaded, isFalse);
    });

    test('si la subida falla, lo que hay en el servidor no se toca; sin Supabase no hay subida', () async {
      final notes = make();
      await notes.start();
      var note = (await notes.save(notes.blank(), title: 'A', body: 'x'))!;
      server.uploadError = 'Sin conexión';
      expect(await notes.upload(note), 'Sin conexión');
      expect(notes.byId(note.id)!.uploadedOnce, isFalse);
      server.uploadError = null;
      await notes.upload(note);
      final id = notes.byId(note.id)!.serverFileId;
      server.uploadError = 'Sin conexión';
      note = (await notes.save(note, title: 'A', body: 'y'))!;
      expect(await notes.update(note), 'Sin conexión');
      expect((notes.byId(note.id)!.serverFileId, server.removed.length), (id, 0));
      final offline = make(withServer: false);
      expect(offline.canUpload, isFalse);
      expect(await offline.upload(note), isNotNull);
    });

    test('si el archivo ya no está en el servidor, la nota deja de marcarse como subida (y no antes de saberlo)', () async {
      final notes = make();
      await notes.start();
      final note = (await notes.save(notes.blank(), title: 'A', body: 'x'))!;
      await notes.upload(note);
      final id = notes.byId(note.id)!.serverFileId!;
      server.known = false;
      server.lose(id);
      expect(notes.byId(note.id)!.onServer, isTrue, reason: 'sin leer el servidor no se sabe');
      server.known = true;
      await server.refresh();
      expect(notes.byId(note.id)!.onServer, isFalse);
      expect((await store.load()).single.serverFileId, isNull);
    });

    test('restaurar una versión guarda antes la actual', () async {
      final notes = make();
      await notes.start();
      var note = (await notes.save(notes.blank(), title: 'A', body: 'uno'))!;
      await notes.upload(note);
      note = (await notes.save(note, title: 'A', body: 'dos (sin subir)'))!;
      final restored = (await notes.restore(note, notes.byId(note.id)!.versions.first))!;
      expect(restored.body, 'uno');
      expect(restored.versions.map((v) => v.pages.single.body), ['uno', 'dos (sin subir)']);
    });

    test('borrar una versión o todo el historial no toca la nota ni el servidor', () async {
      final notes = make();
      await notes.start();
      var note = (await notes.save(notes.blank(), title: 'A', body: 'uno'))!;
      await notes.upload(note);
      note = (await notes.save(note, title: 'A', body: 'dos'))!;
      await notes.update(note);
      note = (await notes.save(note, title: 'A', body: 'tres'))!;
      await notes.update(note);
      expect(notes.byId(note.id)!.versions.map((v) => v.pages.single.body), ['uno', 'dos', 'tres']);
      await notes.deleteVersion(note, 1);
      expect(notes.byId(note.id)!.versions.map((v) => v.pages.single.body), ['uno', 'tres']);
      await notes.clearHistory(note);
      final after = notes.byId(note.id)!;
      expect(after.versions.length, 0);
      expect((after.body, after.onServer, server.files.length), ('tres', true, 1));
      expect((await store.load()).single.versions.length, 0, reason: 'queda guardado');
    });

    test('cápsulas: crear, mover notas y, al borrarla, sus notas pasan a General', () async {
      final notes = make();
      await notes.start();
      final kyora = (await notes.addCapsule('  Kyora '))!;
      expect(await notes.addCapsule('  '), isNull);
      final a = (await notes.save(notes.blank(capsule: kyora.id), title: 'A', body: 'x'))!;
      final b = (await notes.save(notes.blank(), title: 'B', body: 'y'))!;
      expect(notes.notesIn(kyora.id).map((n) => n.id), [a.id]);
      expect(notes.notesIn(NotesController.general).map((n) => n.id), [b.id]);
      await notes.move(notes.byId(b.id)!, kyora.id);
      expect(notes.notesIn(kyora.id).length, 2);
      await notes.renameCapsule(kyora.id, 'Kyora 2');
      expect(notes.capsuleName(kyora.id), 'Kyora 2');
      await notes.deleteCapsule(kyora.id);
      expect(notes.notesIn(NotesController.general).length, 2);
      final again = make();
      await again.start();
      expect((again.capsules.length, again.items.length), (0, 2));
    });

    test('lo guardado vuelve al abrir la app', () async {
      final first = make();
      await first.start();
      await first.addCapsule('Ideas');
      await first.save(first.blank(), title: 'Persistente', body: 'sigo aquí');
      final second = make();
      await second.start();
      expect(second.items.single.title, 'Persistente');
      expect(second.capsules.single.name, 'Ideas');
    });
  });

  group('NotesSection', () {
    Future<NotesController> open(WidgetTester tester, {bool withServer = true, SpeechInput? speech, bool inside = true, NotesController? controller}) async {
      useLandscape(tester);
      final notes = controller ?? make(withServer: withServer);
      if (controller == null) {
        await tester.runAsync(notes.start);
        addTearDown(notes.dispose);
      }
      await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: NotesSection(notes: notes, speech: speech))));
      await tester.pumpAndSettle();
      if (inside) {
        await tester.tap(find.byKey(const Key('capsule-general')));
        await tester.pumpAndSettle();
      }
      return notes;
    }

    Future<void> settle(WidgetTester tester) async {
      await tester.pump(NotesSection.saveDelay + const Duration(milliseconds: 50));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
    }

    Future<void> dictate(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('note-mic')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await settle(tester);
    }

    String field(WidgetTester tester, String key) => tester.widget<TextField>(find.byKey(Key(key))).controller!.text;

    testWidgets('dictar añade lo que se oye al final del texto y la nota se guarda sola', (tester) async {
      final speech = FakeSpeechInput(script: const [SpeechPartial('y'), SpeechFinal(['y huevos'])]);
      final notes = await open(tester, speech: speech);
      await tester.enterText(find.byKey(const Key('note-body')), 'leche');
      await dictate(tester);
      expect(speech.listens, 1);
      expect(field(tester, 'note-body'), 'leche y huevos');
      expect(notes.items.single.body, 'leche y huevos');
    });

    testWidgets('el micrófono se apaga al pulsarlo otra vez aunque el reconocedor no avise', (tester) async {
      final speech = _EndlessSpeech();
      addTearDown(speech.events.close);
      await open(tester, speech: speech);
      await tester.tap(find.byKey(const Key('note-mic')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
      speech.events.add(const SpeechPartial('hola'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
      expect(tester.widget<Text>(find.byKey(const Key('note-status'))).data, 'ESCUCHANDO…');
      await tester.tap(find.byKey(const Key('note-mic')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await settle(tester);
      expect(speech.stops, 1);
      expect(tester.widget<Text>(find.byKey(const Key('note-status'))).data, isNot('ESCUCHANDO…'));
      expect(field(tester, 'note-body'), 'hola', reason: 'lo oído se queda');
    });

    testWidgets('si estás en el título, dicta en el título', (tester) async {
      final speech = FakeSpeechInput(script: const [SpeechFinal(['Compras'])]);
      final notes = await open(tester, speech: speech);
      await tester.tap(find.byKey(const Key('note-title')));
      await tester.pump();
      await dictate(tester);
      expect(field(tester, 'note-title'), 'Compras');
      expect(field(tester, 'note-body'), '');
      expect(notes.items.single.title, 'Compras');
    });

    testWidgets('sin reconocedor de voz lo dice; sin dictado no hay botón de micrófono', (tester) async {
      await open(tester, speech: FakeSpeechInput(available: false));
      await tester.tap(find.byKey(const Key('note-mic')));
      await tester.pumpAndSettle();
      expect(find.textContaining('no tiene reconocimiento de voz'), findsOneWidget);
    });

    testWidgets('sin dictado no hay botón de micrófono', (tester) async {
      await open(tester);
      expect(find.byKey(const Key('note-mic')), findsNothing);
    });

    testWidgets('primero las cápsulas: crear una, entrar, escribir una nota dentro y volver', (tester) async {
      final notes = await open(tester, inside: false);
      expect(find.byKey(const Key('capsule-general')), findsOneWidget);
      expect(find.byKey(const Key('note-new')), findsNothing);
      await tester.tap(find.byKey(const Key('capsule-new')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('holo-prompt-field')), 'Kyora');
      await tester.tap(find.byKey(const Key('holo-prompt-ok')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.descendant(of: find.byKey(const Key('capsule-name')), matching: find.byType(Text))).data, isNotEmpty);
      await tester.enterText(find.byKey(const Key('note-title')), 'Ideas');
      await settle(tester);
      final kyora = notes.capsules.single;
      expect(notes.notesIn(kyora.id).single.title, 'Ideas');
      await tester.tap(find.byKey(const Key('capsule-back')));
      await tester.pumpAndSettle();
      expect(find.byKey(Key('capsule-${kyora.id}')), findsOneWidget);
      expect(find.byKey(const Key('capsule-general')), findsOneWidget);
    });

    testWidgets('escribir guarda solo (sin pulsar nada) y la nota sale en la lista', (tester) async {
      final notes = await open(tester);
      expect(find.text('SIN NOTAS'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('note-title')), 'Lista');
      await tester.enterText(find.byKey(const Key('note-body')), 'pan');
      await settle(tester);
      expect(notes.items.single.title, 'Lista');
      expect(notes.items.single.body, 'pan');
      expect(find.text('Lista'), findsWidgets);
      expect(tester.widget<Text>(find.byKey(const Key('note-status'))).data, contains('SOLO EN ESTE TELÉFONO'));
    });

    testWidgets('Subir; ya subida, el mismo botón la quita del servidor; si cambia sale Actualizar; se puede volver a subir', (tester) async {
      final notes = await open(tester);
      String tip(String key) => tester.widget<Tooltip>(find.descendant(of: find.byKey(Key(key)), matching: find.byType(Tooltip))).message!;
      await tester.enterText(find.byKey(const Key('note-title')), 'Para subir');
      await tester.enterText(find.byKey(const Key('note-body')), 'contenido');
      expect(tip('note-upload'), 'Subir al servidor');
      expect(find.byKey(const Key('note-update')), findsNothing);
      await tester.tap(find.byKey(const Key('note-upload')));
      await settle(tester);
      expect(server.uploads.single.name, 'Para subir.md');
      final note = notes.items.single;
      expect(tester.widget<Text>(find.byKey(const Key('note-status'))).data, startsWith('EN EL SERVIDOR'));
      expect(find.byKey(const Key('note-on-server')), findsOneWidget);
      expect(find.byKey(Key('note-server-${note.id}')), findsOneWidget);
      expect(tip('note-upload'), 'Quitar del servidor');
      expect(find.byKey(const Key('note-update')), findsNothing, reason: 'sin cambios no hay nada que actualizar');
      // cambia: Actualizar sube la nueva y borra la vieja
      await tester.enterText(find.byKey(const Key('note-body')), 'contenido nuevo');
      await settle(tester);
      await tester.tap(find.byKey(const Key('note-update')));
      await settle(tester);
      expect(server.uploads.length, 2);
      expect(server.files.values.single, '# Para subir\n\ncontenido nuevo');
      expect(find.byKey(const Key('note-update')), findsNothing);
      // quitar del servidor (el mismo botón)
      await tester.tap(find.byKey(const Key('note-upload')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Quitar'));
      await settle(tester);
      expect(server.files.length, 0);
      expect(find.byKey(const Key('note-on-server')), findsNothing);
      expect(tester.widget<Text>(find.byKey(const Key('note-status'))).data, contains('YA NO ESTÁ EN EL SERVIDOR'));
      expect(notes.items.single.title, 'Para subir', reason: 'sigue en el teléfono');
      // y vuelve a ser Subir
      expect(tip('note-upload'), 'Subir al servidor');
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('note-upload')));
      await settle(tester);
      expect(server.files.values.single, '# Para subir\n\ncontenido nuevo');
      expect(find.byKey(const Key('note-on-server')), findsOneWidget);
    });

    testWidgets('sin Supabase el botón de subir sigue ahí y explica por qué no sube', (tester) async {
      await open(tester, withServer: false);
      expect(find.byKey(const Key('note-delete')), findsOneWidget);
      expect(find.byKey(const Key('note-history')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('note-body')), 'algo');
      await tester.tap(find.byKey(const Key('note-upload')));
      await settle(tester);
      expect(find.textContaining('hace falta tener sesión'), findsOneWidget);
    });

    testWidgets('páginas: añadir una con su título, cambiar entre ellas y subir la nota como secciones', (tester) async {
      final notes = await open(tester);
      await tester.enterText(find.byKey(const Key('note-title')), 'Plan');
      await tester.enterText(find.byKey(const Key('note-page-title')), 'Intro');
      await tester.enterText(find.byKey(const Key('note-body')), 'uno');
      await tester.tap(find.byKey(const Key('note-page-add')));
      await tester.pumpAndSettle();
      expect(field(tester, 'note-body'), '');
      await tester.enterText(find.byKey(const Key('note-page-title')), 'Ideas');
      await tester.enterText(find.byKey(const Key('note-body')), 'dos');
      await settle(tester);
      expect(notes.items.single.pages.map((p) => (p.title, p.body)), [('Intro', 'uno'), ('Ideas', 'dos')]);
      await tester.tap(find.byKey(const Key('note-page-0')));
      await tester.pumpAndSettle();
      expect((field(tester, 'note-page-title'), field(tester, 'note-body')), ('Intro', 'uno'));
      await tester.tap(find.byKey(const Key('note-upload')));
      await settle(tester);
      expect(server.uploads.single.text, '# Plan\n\n## Intro\n\nuno\n\n## Ideas\n\ndos');
    });

    testWidgets('el historial enseña las versiones y restaura una', (tester) async {
      final notes = await open(tester);
      await tester.enterText(find.byKey(const Key('note-title')), 'Diario');
      await tester.enterText(find.byKey(const Key('note-body')), 'primera');
      await tester.tap(find.byKey(const Key('note-upload')));
      await settle(tester);
      await tester.enterText(find.byKey(const Key('note-body')), 'segunda');
      await settle(tester);
      await tester.tap(find.byKey(const Key('note-update')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('note-history')));
      await settle(tester);
      expect(find.byKey(const Key('note-version-0')), findsOneWidget);
      expect(find.byKey(const Key('note-version-1')), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('note-version-text'))).data, '# Diario\n\nsegunda');
      await tester.tap(find.byKey(const Key('note-version-1')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const Key('note-version-text'))).data, '# Diario\n\nprimera');
      await tester.pump(const Duration(seconds: 10)); // que se vaya el aviso de «actualizada» (tapa el botón)
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('note-version-restore')));
      await settle(tester);
      expect(find.byKey(const Key('note-history-view')), findsNothing);
      expect(field(tester, 'note-body'), 'primera');
      expect(notes.items.single.body, 'primera');
    });

    testWidgets('en el historial se borra una versión o todo, con confirmación', (tester) async {
      final notes = await open(tester);
      await tester.enterText(find.byKey(const Key('note-title')), 'Diario');
      await tester.enterText(find.byKey(const Key('note-body')), 'primera');
      await tester.tap(find.byKey(const Key('note-upload')));
      await settle(tester);
      await tester.enterText(find.byKey(const Key('note-body')), 'segunda');
      await settle(tester);
      await tester.tap(find.byKey(const Key('note-update')));
      await settle(tester);
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('note-history')));
      await settle(tester);
      // la más nueva (arriba) se borra
      await tester.tap(find.byKey(const Key('note-version-delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Borrar'));
      await settle(tester);
      expect(notes.items.single.versions.map((v) => v.pages.single.body), ['primera']);
      expect(find.byKey(const Key('note-version-1')), findsNothing);
      expect(tester.widget<Text>(find.byKey(const Key('note-version-text'))).data, '# Diario\n\nprimera');
      // vaciar
      await tester.tap(find.byKey(const Key('note-history-clear')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Borrar'));
      await settle(tester);
      expect(notes.items.single.versions.length, 0);
      expect(find.text('SIN VERSIONES\nSE GUARDAN AL SUBIR O ACTUALIZAR'), findsOneWidget);
      expect(notes.items.single.body, 'segunda', reason: 'la nota no cambia');
    });

    testWidgets('«+» abre una nota nueva y tocar otra de la lista la abre; borrar pide confirmación', (tester) async {
      final notes = await open(tester);
      await tester.runAsync(() async {
        await notes.save(notes.blank(), title: 'Una', body: '1');
        await notes.save(notes.blank(), title: 'Dos', body: '2');
      });
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('notes-count')), findsOneWidget);
      await tester.tap(find.text('Una'));
      await tester.pumpAndSettle();
      expect(field(tester, 'note-title'), 'Una');
      await tester.tap(find.byKey(const Key('note-new')));
      await tester.pumpAndSettle();
      expect(field(tester, 'note-title'), '');
      await tester.tap(find.text('Dos'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('note-delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Borrar'));
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pumpAndSettle();
      expect(notes.items.map((n) => n.title), ['Una']);
    });

  });
}
