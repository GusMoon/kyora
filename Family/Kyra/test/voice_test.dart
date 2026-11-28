import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_chat/data/voice_reader.dart';
import 'package:kyora_chat/voice/voice_commands.dart';
import 'package:kyora_chat/models/profile.dart';
import 'package:kyora_chat/state/music_controller.dart';
import 'package:kyora_chat/state/voice_controller.dart';
import 'package:kyora_chat/theme.dart';
import 'package:kyora_chat/ui/settings_page.dart';

import 'auth_gate_test.dart' show FakeAccount;
import 'music_test.dart' show FakeMusicBackend, FakeSaver, MemoryMusicStore;

/// La voz de KyraAdmin (lee las notificaciones con la pantalla apagada): su controlador y su ficha en Configuración. Los comandos de voz («abre
/// WhatsApp», mantener dos dedos quietos, «Kyra») se prueban en `app_command_test.dart`.
void main() {
  group('la voz de KyraAdmin', () {
    test('lee la configuración y el permiso; encender y elegir apps se guarda', () async {
      final reader = FakeVoiceReader(granted: true, config: const VoiceConfig(enabled: false, packages: {'com.whatsapp'}));
      final voice = VoiceController(reader);
      addTearDown(voice.dispose);
      await voice.refresh();
      expect(voice.granted, isTrue);
      expect(voice.reads('com.whatsapp'), isTrue);
      await voice.setEnabled(true);
      await voice.toggle(kyraChatPackage);
      await voice.toggle('com.whatsapp');
      expect(reader.config.enabled, isTrue);
      expect(reader.config.packages, {kyraChatPackage});
      await voice.test();
      expect(reader.spoken, hasLength(1));
      await voice.openAccessSettings();
      expect(reader.openedSettings, 1);
    });

    Future<void> openSettings(WidgetTester tester, {VoiceController? voice}) async {
      // ronda 18: la ficha de voz es larga (escucha, comandos, avisos, batería, cómo suena y las apps)
      tester.view.physicalSize = const Size(420, 4800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final music = MusicController(FakeMusicBackend(), MemoryMusicStore(since: DateTime.utc(2026, 10, 1)), FakeSaver());
      addTearDown(music.dispose);
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: SettingsPage(music: music, role: Role.admin, onSignOut: () async {}, account: FakeAccount(uid: 'u1'), voice: voice),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('la ficha «Voz» sale solo si hay voz (KyraAdmin)', (tester) async {
      await openSettings(tester);
      expect(find.byKey(const Key('mosaic-tile-voice')), findsNothing);
    });

    testWidgets('en la ficha se enciende, se ve si falta el permiso y se elige el chat de Kyra', (tester) async {
      final reader = FakeVoiceReader();
      final voice = VoiceController(reader);
      addTearDown(voice.dispose);
      await openSettings(tester, voice: voice);
      expect(find.byKey(const Key('mosaic-tile-voice')), findsOneWidget);
      await tester.tap(find.byKey(const Key('mosaic-tile-voice')));
      await tester.pumpAndSettle();
      expect(find.text('Dar acceso a notificaciones'), findsOneWidget);
      // ronda 18: antes van los comandos; los avisos quedan más abajo
      await tester.ensureVisible(find.byKey(const Key('voice-access')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('voice-access')));
      await tester.pumpAndSettle();
      expect(reader.openedSettings, 1);
      await tester.ensureVisible(find.byKey(const Key('voice-enabled')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('voice-enabled')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('voice-app-kyra')));
      await tester.tap(find.byKey(const Key('voice-app-kyra')));
      await tester.pumpAndSettle();
      expect(reader.config.enabled, isTrue);
      expect(reader.config.packages, {kyraChatPackage});
    });

    testWidgets('ronda 18: comandos, avisos, batería y escucha se guardan', (tester) async {
      final reader = FakeVoiceReader()..wake = const WakeStatus(available: true, enabled: true, modelReady: true, microphone: true);
      final voice = VoiceController(reader);
      addTearDown(voice.dispose);
      await openSettings(tester, voice: voice);
      await tester.tap(find.byKey(const Key('mosaic-tile-voice')));
      await tester.pumpAndSettle();
      Future<void> tap(String key) async {
        await tester.ensureVisible(find.byKey(Key(key)));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(Key(key)));
        await tester.pumpAndSettle();
      }

      // un comando apagado
      expect(voice.commands.allows(VoiceSkill.music), isTrue);
      await tap('voice-skill-music');
      expect(voice.commands.allows(VoiceSkill.music), isFalse);
      // avisos de batería: al encender sale su nivel
      await tap('battery-full-on');
      expect(reader.assist.batteryFullOn, isTrue);
      expect(find.byKey(const Key('battery-full')), findsOneWidget);
      await tap('battery-test');
      expect(reader.batteryTests, 1);
      // pausar lo que suena (encendido de serie) y leer siempre
      await tap('voice-pause-audio');
      expect(reader.assist.pauseAudio, isFalse);
      await tap('voice-read-always');
      expect(reader.assist.readAlways, isTrue);
      // qué tan fácil despierta
      await tap('wake-sensitivity-0');
      expect(reader.assist.wakeSensitivity, 0);
    });

    testWidgets('los interruptores de comandos se mueven en pantalla al tocarlos (no solo cambian lo guardado)', (tester) async {
      final reader = FakeVoiceReader();
      final voice = VoiceController(reader);
      addTearDown(voice.dispose);
      await openSettings(tester, voice: voice);
      await tester.tap(find.byKey(const Key('mosaic-tile-voice')));
      await tester.pumpAndSettle();
      bool on(String key) => tester.widget<Switch>(find.descendant(of: find.byKey(Key(key)), matching: find.byType(Switch))).value;
      await tester.ensureVisible(find.byKey(const Key('voice-skill-web')));
      await tester.pumpAndSettle();
      expect(on('voice-skill-web'), isTrue);
      await tester.tap(find.byKey(const Key('voice-skill-web')));
      await tester.pumpAndSettle();
      expect(on('voice-skill-web'), isFalse);
      expect(voice.commands.allows(VoiceSkill.web), isFalse);
      await tester.tap(find.byKey(const Key('voice-skill-web')));
      await tester.pumpAndSettle();
      expect(on('voice-skill-web'), isTrue);
    });

    testWidgets('el botón general apaga toda la voz (atenuada y sin responder) y lo elegido se conserva', (tester) async {
      final reader = FakeVoiceReader()..wake = const WakeStatus(available: true, enabled: true, modelReady: true, microphone: true);
      final voice = VoiceController(reader);
      addTearDown(voice.dispose);
      await openSettings(tester, voice: voice);
      await tester.tap(find.byKey(const Key('mosaic-tile-voice')));
      await tester.pumpAndSettle();
      bool master() => tester.widget<Switch>(find.descendant(of: find.byKey(const Key('voice-master-row')), matching: find.byType(Switch))).value;
      bool body() => tester.widget<IgnorePointer>(find.byKey(const Key('voice-body'))).ignoring;
      expect(master(), isTrue);
      expect(body(), isFalse);
      // algo elegido antes de apagar
      await tester.ensureVisible(find.byKey(const Key('voice-skill-music')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('voice-skill-music')));
      await tester.pumpAndSettle();
      expect(voice.commands.allows(VoiceSkill.music), isFalse);

      await tester.ensureVisible(find.byKey(const Key('voice-master-row')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('voice-master-row')));
      await tester.pumpAndSettle();
      expect(master(), isFalse);
      expect(body(), isTrue);
      expect(voice.active, isFalse);
      expect(reader.assist.masterOn, isFalse); // Android también se entera
      // apagada, no se puede pedir nada (ni lo que estaba encendido)
      expect(voice.commands.allows(VoiceSkill.apps), isFalse);

      await tester.tap(find.byKey(const Key('voice-master-row')));
      await tester.pumpAndSettle();
      expect(master(), isTrue);
      expect(body(), isFalse);
      expect(reader.assist.masterOn, isTrue);
      expect(voice.commands.allows(VoiceSkill.apps), isTrue);
      // lo que estaba apagado antes sigue apagado
      expect(voice.commands.allows(VoiceSkill.music), isFalse);
    });
  });
}
