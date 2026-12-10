import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/data/note_store.dart';
import 'package:kyora_mobile/data/speech_input.dart';
import 'package:kyora_mobile/state/notes_controller.dart';
import 'package:kyora_mobile/theme.dart';
import 'package:kyora_mobile/ui/notes/notes_section.dart';

import 'sections.dart';


void main() {
  late MemoryNoteStore store;
  var clock = DateTime.utc(2026, 12, 6, 10);
  var ids = 0;
  late List<({String name, String mime, String text})> uploads;
  String? uploadError;

  NotesController make({bool withUploader = true}) => NotesController(
    store,
    now: () => clock = clock.add(const Duration(seconds: 1)),
    newId: () => 'n${++ids}',
    uploader: withUploader
        ? ({required String name, required String mime, required Uint8List bytes}) async {
            if (uploadError == null) uploads.add((name: name, mime: mime, text: utf8.decode(bytes)));
            return uploadError;
          }
        : null,
  );

  setUp(() {
    store = MemoryNoteStore();
    ids = 0;
    clock = DateTime.utc(2026, 12, 6, 10);
    uploads = [];
    uploadError = null;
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

    test('subir manda un .md al servidor, apunta cuándo y avisa si la nota cambió después', () async {
      final notes = make();
      await notes.start();
      final note = (await notes.save(notes.blank(), title: 'Plan: Kyora/2', body: 'hola'))!;
      expect(await notes.upload(note), isNull);
      expect(uploads.single.name, 'Plan Kyora2.md');
      expect(uploads.single.mime, 'text/markdown');
      expect(uploads.single.text, '# Plan: Kyora/2\n\nhola');
      expect(notes.byId(note.id)!.uploadedCurrent, isTrue);
      await notes.save(note, title: 'Plan: Kyora/2', body: 'hola otra vez');
      expect(notes.byId(note.id)!.uploadedCurrent, isFalse);
      expect(notes.byId(note.id)!.uploadedAt, isNotNull);
    });

    test('si subir falla, devuelve el error y no marca la nota como subida; sin Supabase no hay subida', () async {
      final notes = make();
      await notes.start();
      final note = (await notes.save(notes.blank(), title: 'A', body: 'x'))!;
      uploadError = 'Sin conexión';
      expect(await notes.upload(note), 'Sin conexión');
      expect(notes.byId(note.id)!.uploadedAt, isNull);
      final offline = make(withUploader: false);
      expect(offline.canUpload, isFalse);
      expect(await offline.upload(note), isNotNull);
    });

    test('lo guardado vuelve al abrir la app', () async {
      final first = make();
      await first.start();
      await first.save(first.blank(), title: 'Persistente', body: 'sigo aquí');
      final second = make();
      await second.start();
      expect(second.items.single.title, 'Persistente');
    });
  });

  group('NotesSection', () {
    Future<NotesController> open(WidgetTester tester, {bool withUploader = true, SpeechInput? speech}) async {
      useLandscape(tester);
      final notes = make(withUploader: withUploader);
      await tester.runAsync(notes.start);
      addTearDown(notes.dispose);
      await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: NotesSection(notes: notes, speech: speech))));
      await tester.pumpAndSettle();
      return notes;
    }

    Future<void> dictate(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('note-mic')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(NotesSection.saveDelay + const Duration(milliseconds: 50));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pumpAndSettle();
    }

    testWidgets('dictar añade lo que se oye al final del texto y la nota se guarda sola', (tester) async {
      final speech = FakeSpeechInput(script: const [SpeechPartial('y'), SpeechFinal(['y huevos'])]);
      final notes = await open(tester, speech: speech);
      await tester.enterText(find.byKey(const Key('note-body')), 'leche');
      await dictate(tester);
      expect(speech.listens, 1);
      expect(tester.widget<TextField>(find.byKey(const Key('note-body'))).controller!.text, 'leche y huevos');
      expect(notes.items.single.body, 'leche y huevos');
    });

    testWidgets('si estás en el título, dicta en el título', (tester) async {
      final speech = FakeSpeechInput(script: const [SpeechFinal(['Compras'])]);
      final notes = await open(tester, speech: speech);
      await tester.tap(find.byKey(const Key('note-title')));
      await tester.pump();
      await dictate(tester);
      expect(tester.widget<TextField>(find.byKey(const Key('note-title'))).controller!.text, 'Compras');
      expect(tester.widget<TextField>(find.byKey(const Key('note-body'))).controller!.text, '');
      expect(notes.items.single.title, 'Compras');
    });

    testWidgets('sin reconocedor de voz lo dice; sin micrófono configurado no hay botón', (tester) async {
      await open(tester, speech: FakeSpeechInput(available: false));
      await tester.tap(find.byKey(const Key('note-mic')));
      await tester.pumpAndSettle();
      expect(find.textContaining('no tiene reconocimiento de voz'), findsOneWidget);
    });

    testWidgets('sin dictado no hay botón de micrófono', (tester) async {
      await open(tester);
      expect(find.byKey(const Key('note-mic')), findsNothing);
    });

    testWidgets('escribir guarda solo (sin pulsar nada) y la nota sale en la lista', (tester) async {
      final notes = await open(tester);
      expect(find.text('SIN NOTAS'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('note-title')), 'Lista');
      await tester.enterText(find.byKey(const Key('note-body')), 'pan');
      await tester.pump(NotesSection.saveDelay + const Duration(milliseconds: 50));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pumpAndSettle();
      expect(notes.items.single.title, 'Lista');
      expect(notes.items.single.body, 'pan');
      expect(find.text('Lista'), findsWidgets);
      expect(tester.widget<Text>(find.byKey(const Key('note-status'))).data, contains('SOLO EN ESTE TELÉFONO'));
    });

    testWidgets('«Subir al servidor» sube la nota y lo dice; el botón no sale sin conexión al servidor', (tester) async {
      final notes = await open(tester);
      await tester.enterText(find.byKey(const Key('note-title')), 'Para subir');
      await tester.enterText(find.byKey(const Key('note-body')), 'contenido');
      await tester.tap(find.byKey(const Key('note-upload')));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(uploads.single.name, 'Para subir.md');
      expect(notes.items.single.uploadedAt, isNotNull);
      expect(tester.widget<Text>(find.byKey(const Key('note-status'))).data, startsWith('SUBIDA AL SERVIDOR'));
    });

    testWidgets('sin Supabase no hay botón de subir', (tester) async {
      await open(tester, withUploader: false);
      expect(find.byKey(const Key('note-upload')), findsNothing);
      expect(find.byKey(const Key('note-delete')), findsOneWidget);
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
      expect(tester.widget<TextField>(find.byKey(const Key('note-title'))).controller!.text, 'Una');
      await tester.tap(find.byKey(const Key('note-new')));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byKey(const Key('note-title'))).controller!.text, '');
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
