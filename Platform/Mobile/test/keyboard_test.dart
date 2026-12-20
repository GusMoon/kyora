import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/data/speech_input.dart';
import 'package:kyora_mobile/KYORA/theme.dart';
import 'package:kyora_mobile/KYORA/ui/keyboard/kyora_keyboard.dart';
import 'package:kyora_mobile/KYORA/ui/keyboard/split_keyboard.dart';

import 'sections.dart';

/// Un dictado que no termina solo: lo que se oye se manda a mano.
class _OpenSpeech extends FakeSpeechInput {
  final StreamController<SpeechEvent> events = StreamController<SpeechEvent>.broadcast();

  @override
  Stream<SpeechEvent> listen({bool offline = false}) {
    listens++;
    return events.stream;
  }
}

void main() {
  late KyoraKeyboard kb;
  late TextEditingController text;
  late List<String> submitted;

  setUp(() {
    kb = KyoraKeyboard();
    TextInput.setInputControl(kb);
    text = TextEditingController();
    submitted = [];
  });

  tearDown(() {
    TextInput.restorePlatformInputControl();
    text.dispose();
    kb.dispose();
  });

  Future<void> open(WidgetTester tester, {bool obscure = false, int? maxLines = 1, TextCapitalization caps = TextCapitalization.sentences}) async {
    useLandscape(tester);
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      builder: (context, child) => SplitKeyboardHost(keyboard: kb, child: child!),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 300,
            child: TextField(
              key: const Key('field'),
              controller: text,
              obscureText: obscure,
              maxLines: maxLines,
              textCapitalization: caps,
              decoration: const InputDecoration(hintText: 'Nombre del álbum'),
              onSubmitted: submitted.add,
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.byKey(const Key('field')));
    await tester.pump();
    await tester.pump();
  }

  Future<void> press(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(Key(key)).first); // el espacio y ?123 están en las dos mitades
    await tester.pump();
  }

  testWidgets('tocar un campo abre el teclado dividido: una mitad a cada lado y el texto en el centro, opaco', (tester) async {
    await open(tester);
    expect(kb.visible, isTrue);
    expect(find.byKey(const Key('split-keyboard')), findsOneWidget);
    final screen = tester.getRect(find.byKey(const Key('split-keyboard')));
    final left = tester.getRect(find.byKey(const Key('keyboard-left')));
    final right = tester.getRect(find.byKey(const Key('keyboard-right')));
    final center = tester.getRect(find.byKey(const Key('keyboard-center')));
    expect(left.left, lessThan(20));
    expect(right.right, greaterThan(screen.right - 20));
    expect(center.left, greaterThan(left.right));
    expect(center.right, lessThan(right.left));
    // las teclas, a lo alto de toda la pantalla y de un tamaño cómodo
    final q = tester.getRect(find.byKey(const Key('key-char-q')));
    expect(q.width, greaterThan(40));
    expect(q.height, greaterThan(50));
    // el rótulo del campo, en el centro
    expect(find.text('NOMBRE DEL ÁLBUM'), findsOneWidget);
  });

  testWidgets('escribe en el campo, con la mayúscula al empezar la frase', (tester) async {
    await open(tester);
    for (final k in ['h', 'o', 'l', 'a']) {
      await press(tester, 'key-char-$k');
    }
    expect(text.text, 'Hola');
    await press(tester, 'key-space');
    await press(tester, 'key-char-y');
    expect(text.text, 'Hola y');
    await press(tester, 'key-backspace');
    expect(text.text, 'Hola ');
  });

  testWidgets('mantener una vocal da su acento; dos espacios ponen un punto', (tester) async {
    await open(tester, caps: TextCapitalization.none);
    final gesture = await tester.startGesture(tester.getCenter(find.byKey(const Key('key-char-a'))));
    await tester.pump(const Duration(milliseconds: 450));
    await gesture.up();
    await tester.pump();
    expect(text.text, 'á');
    await press(tester, 'key-space');
    await press(tester, 'key-space');
    expect(text.text, 'á. ');
  });

  testWidgets('⇧ da una mayúscula y dos toques seguidos las fijan', (tester) async {
    await open(tester, caps: TextCapitalization.none);
    await press(tester, 'key-shift');
    await press(tester, 'key-char-k');
    await press(tester, 'key-char-k');
    expect(text.text, 'Kk');
    await press(tester, 'key-shift');
    await press(tester, 'key-shift');
    expect(kb.shift, KeyboardShift.lock);
    await press(tester, 'key-char-o');
    await press(tester, 'key-char-k');
    expect(text.text, 'KkOK');
  });

  testWidgets('«intro» acepta un campo de una línea y salta de línea en uno de varias', (tester) async {
    await open(tester, caps: TextCapitalization.none);
    await press(tester, 'key-char-x');
    await press(tester, 'key-enter');
    expect(submitted, ['x']);
  });

  testWidgets('en un campo de varias líneas, «intro» es un salto de línea', (tester) async {
    await open(tester, maxLines: 4, caps: TextCapitalization.none);
    await press(tester, 'key-char-a');
    await press(tester, 'key-enter');
    await press(tester, 'key-char-b');
    expect(text.text, 'a\nb');
  });

  testWidgets('?123 cambia a números y signos; las contraseñas salen en puntos en el centro', (tester) async {
    await open(tester, obscure: true, caps: TextCapitalization.none);
    await press(tester, 'key-page');
    await press(tester, 'key-char-@');
    await press(tester, 'key-char-7');
    expect(text.text, '@7');
    expect(find.byKey(const Key('kb-copy')), findsNothing);
  });

  testWidgets('«atrás» y el botón de ocultar cierran el teclado sin tocar lo demás', (tester) async {
    await open(tester);
    expect(await kb.didPopRoute(), isTrue);
    await tester.pump();
    await tester.pump();
    expect(kb.visible, isFalse);
    expect(find.byKey(const Key('split-keyboard')), findsNothing);
    // con el teclado cerrado, «atrás» sigue su camino
    expect(await kb.didPopRoute(), isFalse);
    await tester.tap(find.byKey(const Key('field')));
    await tester.pump();
    await tester.pump();
    expect(kb.visible, isTrue);
    await press(tester, 'kb-close');
    await tester.pump();
    expect(find.byKey(const Key('split-keyboard')), findsNothing);
  });

  testWidgets('las flechas del centro mueven el cursor y se escribe donde esté', (tester) async {
    await open(tester, caps: TextCapitalization.none);
    await press(tester, 'key-char-a');
    await press(tester, 'key-char-c');
    await press(tester, 'kb-left');
    await press(tester, 'key-char-b');
    expect(text.text, 'abc');
    expect(text.selection.baseOffset, 2);
  });

  Future<void> wait(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }

  testWidgets('el micrófono del teclado dicta donde está el cursor, las veces que haga falta', (tester) async {
    final speech = FakeSpeechInput(script: const [SpeechPartial('hola'), SpeechFinal(['hola mundo'])]);
    kb.speech = speech;
    await open(tester, caps: TextCapitalization.none);
    await press(tester, 'key-char-a');
    await press(tester, 'kb-mic');
    await wait(tester);
    expect(text.text, 'a hola mundo');
    expect(kb.listening, isFalse);
    // otra vez, en medio del texto
    speech.script = const [SpeechFinal(['y'])];
    kb.setCursor(1);
    await tester.pump();
    await press(tester, 'kb-mic');
    await wait(tester);
    expect(text.text, 'a y hola mundo');
    expect(speech.listens, 2);
  });

  testWidgets('el micrófono se apaga al tocarlo otra vez o al escribir; lo oído se queda', (tester) async {
    final speech = _OpenSpeech();
    addTearDown(speech.events.close);
    kb.speech = speech;
    await open(tester, caps: TextCapitalization.none);
    await press(tester, 'kb-mic');
    await wait(tester);
    expect(kb.listening, isTrue);
    expect(find.text('ESCUCHANDO… HABLA'), findsOneWidget);
    speech.events.add(const SpeechPartial('compra'));
    await wait(tester);
    expect(text.text, 'compra');
    await press(tester, 'kb-mic');
    expect(kb.listening, isFalse);
    expect(speech.stops, 1);
    expect(text.text, 'compra');
    // escribir a mano mientras escucha también lo para
    await press(tester, 'kb-mic');
    await wait(tester);
    expect(kb.listening, isTrue);
    await press(tester, 'key-char-s');
    expect(kb.listening, isFalse);
    expect(text.text, 'compras');
  });

  testWidgets('sin reconocedor lo dice en el teclado y el aviso se va solo', (tester) async {
    kb.speech = FakeSpeechInput(available: false);
    await open(tester);
    await press(tester, 'kb-mic');
    await wait(tester);
    expect(find.text('Este teléfono no tiene reconocimiento de voz.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    expect(find.text('Este teléfono no tiene reconocimiento de voz.'), findsNothing);
  });

  testWidgets('en un campo de contraseña no hay micrófono', (tester) async {
    kb.speech = FakeSpeechInput();
    await open(tester, obscure: true);
    expect(find.byKey(const Key('kb-mic')), findsNothing);
  });
}
