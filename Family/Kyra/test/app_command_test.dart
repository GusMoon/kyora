import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_chat/data/dock_store.dart';
import 'package:kyora_chat/data/installed_apps.dart';
import 'package:kyora_chat/data/speech_input.dart';
import 'package:kyora_chat/state/dock_controller.dart';
import 'package:kyora_chat/theme.dart';
import 'package:kyora_chat/ui/section_host.dart';
import 'package:kyora_chat/ui/widgets/app_backdrop.dart';
import 'package:kyora_chat/ui/widgets/app_section.dart';
import 'package:kyora_chat/util/app_command.dart';
import 'package:kyora_chat/voice/voice_commands.dart';

import 'home_page_test.dart' show app;
import 'sections.dart' show holdTwoFingers;

/// Los **comandos de voz**: entender «abre WhatsApp» y abrir esa app.
void main() {
  final apps = [
    app('com.whatsapp', 'WhatsApp'),
    app('com.spotify.music', 'Spotify'),
    app('com.google.android.apps.maps', 'Google Maps'),
    app('com.android.camera', 'Cámara'),
    app('com.instagram.android', 'Instagram'),
  ];

  String? open(List<String> said) => matchAppCommand(said, apps)?.app.package;

  group('entender el comando', () {
    test('lo que se quiere abrir: sin el nombre de Kyra, el verbo, los artículos ni «por favor»', () {
      expect(commandTarget('Abre WhatsApp'), 'whatsapp');
      expect(commandTarget('Oye Kira, ábreme la aplicación de Spotify, por favor'), 'spotify');
      expect(commandTarget('abrir el Instagram'), 'instagram');
      expect(commandTarget('Cámara'), 'camara');
      expect(commandTarget('abre'), '');
    });

    test('abre la app que se pide, aunque se diga distinto o el reconocedor la escriba separada', () {
      expect(open(['abre WhatsApp']), 'com.whatsapp');
      expect(open(['abre whats app']), 'com.whatsapp');
      expect(open(['ábreme la aplicación de Spotify']), 'com.spotify.music');
      expect(open(['abre maps']), 'com.google.android.apps.maps');
      expect(open(['abre la camara']), 'com.android.camera');
      expect(open(['abre instagran']), 'com.instagram.android'); // una letra mal entendida
    });

    test('mira todas las alternativas del reconocedor', () {
      expect(open(['abre el sapo tifi', 'abre spotify']), 'com.spotify.music');
    });

    test('si nada se parece lo bastante, no abre nada', () {
      expect(open(['abre el banco']), isNull);
      expect(open(['']), isNull);
      expect(open(const []), isNull);
    });
  });

  group('en la app', () {
    late FakeInstalledApps installed;
    late DockController dock;
    late FakeSpeechInput speech;

    Future<void> open(WidgetTester tester, {required List<SpeechEvent> script, bool cyber = false, VoiceCommands? commands}) async {
      useCyberStyle(cyber);
      addTearDown(() => useCyberStyle(false));
      installed = FakeInstalledApps(apps);
      dock = DockController(MemoryDockStore(), installed);
      addTearDown(dock.dispose);
      speech = FakeSpeechInput(script: script);
      await tester.runAsync(dock.refresh);
      tester.view.physicalSize = const Size(400, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        builder: (context, child) => AppBackdrop(child: child!),
        home: SectionHost(
          dock: dock,
          speech: speech,
          voiceCommands: commands,
          sections: [AppSection(id: 'home', icon: Icons.home_outlined, label: 'Inicio', builder: (_) => const Center(child: Text('Pantalla Inicio')))],
        ),
      ));
      await tester.pumpAndSettle();
    }

    for (final cyber in [false, true]) {
      testWidgets('${cyber ? 'CyberKyora' : 'KyraFamily'}: dos dedos quietos → escucha, entiende «abre WhatsApp», lo dice y abre la app', (tester) async {
        await open(tester, cyber: cyber, script: const [SpeechLevel(0.4), SpeechPartial('abre whats'), SpeechFinal(['abre WhatsApp'])]);
        await holdTwoFingers(tester);
        expect(find.byKey(const Key('voice-command')), findsOneWidget);
        expect(speech.listens, 1);
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.widget<Text>(find.byKey(const Key('voice-heard'))).data, 'WHATSAPP');
        expect(speech.said, ['Abriendo WhatsApp']);
        await tester.pump(const Duration(milliseconds: 700));
        await tester.pumpAndSettle();
        expect(installed.launched, ['com.whatsapp']);
        expect(find.byKey(const Key('voice-command')), findsNothing);
      });
    }

    testWidgets('si no encuentra la app lo dice y se cierra solo; tocar lo cierra antes', (tester) async {
      await open(tester, script: const [SpeechFinal(['abre el banco'])]);
      await holdTwoFingers(tester);
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.widget<Text>(find.byKey(const Key('voice-stage'))).data, 'NO SE PUDO');
      expect(speech.said, ['No encontré «banco».']);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('voice-command')), findsNothing);
      expect(installed.launched, isEmpty);
      expect(find.text('Pantalla Inicio'), findsOneWidget);

      speech.script = const [SpeechPartial('abre')];
      await holdTwoFingers(tester);
      await tester.tapAt(const Offset(200, 60));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('voice-command')), findsNothing);
    });

    testWidgets('con la voz de Kyra apagada, dos dedos y «Kyra» no abren nada', (tester) async {
      await open(tester, script: const [SpeechFinal(['abre spotify'])], commands: VoiceCommands.memory(active: false));
      await holdTwoFingers(tester);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('voice-command')), findsNothing);
      expect(speech.listens, 0);
      speech.wake();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('voice-command')), findsNothing);
      expect(speech.listens, 0);
    });

    testWidgets('sin permiso del micrófono avisa', (tester) async {
      await open(tester, script: const [SpeechError('permission')]);
      await holdTwoFingers(tester);
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Kyra necesita permiso para usar el micrófono.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
    });

    testWidgets('al oír «Kyra» se abre el comando de voz', (tester) async {
      await open(tester, script: const [SpeechFinal(['abre spotify'])]);
      speech.wake();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const Key('voice-command')), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
      expect(installed.launched, ['com.spotify.music']);
    });
  });
}
