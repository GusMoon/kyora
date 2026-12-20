import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/data/agenda_store.dart';
import 'package:kyora_mobile/KYORA/data/dock_store.dart';
import 'package:kyora_mobile/KYORA/data/installed_apps.dart';
import 'package:kyora_mobile/KYORA/data/speaker.dart';
import 'package:kyora_mobile/KYORA/data/speech_input.dart';
import 'package:kyora_mobile/KYORA/data/system_info.dart';
import 'package:kyora_mobile/KYORA/data/weather_service.dart';
import 'package:kyora_mobile/KYORA/data/weather_store.dart';
import 'package:kyora_mobile/KYORA/state/agenda_controller.dart';
import 'package:kyora_mobile/KYORA/state/dock_controller.dart';
import 'package:kyora_mobile/KYORA/state/system_controller.dart';
import 'package:kyora_mobile/KYORA/state/weather_controller.dart';
import 'package:kyora_mobile/KYORA/theme.dart';
import 'package:kyora_mobile/KYORA/ui/voice/voice_button.dart';
import 'package:kyora_mobile/KYORA/voice/voice_assistant.dart';
import 'package:kyora_mobile/KYORA/voice/voice_intent.dart';

class _Weather implements WeatherBackend {
  @override
  Future<Weather> fetch(String city) async => const Weather(city: 'Monterrey', temperature: 21.6, code: 0, high: 27, low: 14);
}

final now = DateTime(2026, 12, 7, 10); // lunes

void main() {
  group('lo que se entiende', () {
    VoiceIntent p(String s) => parseCommand(s, now);

    test('la linterna: prender, apagar y cambiar', () {
      expect(p('prende la linterna'), isA<Torch>().having((t) => t.on, 'on', true));
      expect(p('Kyora, enciende la lámpara por favor'), isA<Torch>().having((t) => t.on, 'on', true));
      expect(p('apaga la linterna'), isA<Torch>().having((t) => t.on, 'on', false));
      expect(p('linterna'), isA<Torch>().having((t) => t.on, 'on', null));
    });

    test('apagar el celular, la pantalla y la música no se confunden', () {
      expect(p('apaga el celular'), isA<PowerOff>());
      expect(p('apaga el teléfono'), isA<PowerOff>());
      expect(p('reinicia el cel'), isA<PowerOff>());
      expect(p('apaga la pantalla'), isA<LockScreen>());
      expect(p('apaga la música'), isA<MusicControl>().having((m) => m.action, 'action', MusicAction.pause));
      expect(p('siguiente canción'), isA<MusicControl>().having((m) => m.action, 'action', MusicAction.next));
    });

    test('clima, estado, hora y fecha', () {
      expect(p('¿qué clima hace?'), isA<QueryWeather>());
      expect(p('va a llover hoy'), isA<QueryWeather>());
      expect(p('¿cuánta batería tengo?'), isA<QueryStatus>().having((s) => s.kind, 'kind', StatusKind.battery));
      expect(p('cómo está el celular'), isA<QueryStatus>().having((s) => s.kind, 'kind', StatusKind.all));
      expect(p('cuánto espacio me queda'), isA<QueryStatus>().having((s) => s.kind, 'kind', StatusKind.storage));
      expect(p('qué hora es'), isA<QueryTime>().having((q) => q.date, 'date', false));
      expect(p('qué día es hoy'), isA<QueryTime>().having((q) => q.date, 'date', true));
    });

    test('abrir una sección o una app', () {
      expect(p('abre el calendario'), isA<OpenSection>().having((o) => o.id, 'id', 'calendar'));
      expect(p('ve a la configuración'), isA<OpenSection>().having((o) => o.id, 'id', 'config'));
      expect(p('abre los contactos'), isA<OpenSection>().having((o) => o.id, 'id', 'chat'));
      expect(p('inicio'), isA<OpenSection>().having((o) => o.id, 'id', null));
      expect(p('abre WhatsApp'), isA<OpenApp>().having((o) => o.target, 'target', 'whatsapp'));
    });

    test('recordatorios y tareas, aunque digan palabras de otros comandos', () {
      final r = p('recuérdame cargar la batería mañana a las 9');
      expect(r, isA<CreateReminder>());
      r as CreateReminder;
      expect(r.title, 'cargar la bateria');
      expect(r.when.resolve(now).day, 8);
      final t = p('nueva tarea comprar pan');
      expect(t, isA<CreateTask>().having((t) => t.title, 'title', 'comprar pan'));
      expect(p('cancela'), isA<Cancel>());
      expect(p('haz un baile'), isA<Unknown>());
    });
  });

  group('lo que se hace', () {
    late FakeSystemInfo info;
    late SystemController system;
    late AgendaController agenda;
    late VoiceAssistant assistant;

    setUp(() {
      info = FakeSystemInfo(const SystemStats(
        battery: 64,
        charging: true,
        wifi: true,
        ssid: 'Casa',
        wifiRssi: -50,
        wifiLevel: 4,
        ramTotal: 8 * 1024 * 1024 * 1024,
        ramFree: 4 * 1024 * 1024 * 1024,
        storageTotal: 128 * 1024 * 1024 * 1024,
        storageFree: 32 * 1024 * 1024 * 1024,
      ));
      system = SystemController(info, every: const Duration(hours: 1));
      agenda = AgendaController(MemoryAgendaStore(), now: () => now);
      assistant = VoiceAssistant(VoiceTools(system: system, agenda: agenda), now: () => now);
    });

    tearDown(() {
      system.dispose();
      agenda.dispose();
    });

    test('la linterna se prende, se apaga y se cambia', () async {
      expect((await assistant.handle(['prende la linterna'])).text, 'Linterna encendida.');
      expect(info.torch, isTrue);
      expect((await assistant.handle(['linterna'])).text, 'Linterna apagada.');
      expect(info.torch, isFalse);
      info.hasTorch = false;
      expect((await assistant.handle(['prende la linterna'])).ok, isFalse);
    });

    test('«apaga el celular» abre el menú de apagado; sin el servicio lo explica', () async {
      final reply = await assistant.handle(['apaga el celular']);
      expect(reply.ok, isTrue);
      expect(info.opened, contains('power'));
      info.lockService = false;
      final off = await assistant.handle(['apaga el celular']);
      expect(off.ok, isFalse);
      expect(off.text, contains('Accesibilidad'));
    });

    test('el estado del teléfono se dice en palabras', () async {
      expect((await assistant.handle(['cuánta batería tengo'])).text, 'Batería al 64 por ciento, cargando.');
      final all = (await assistant.handle(['cómo está el celular'])).text;
      expect(all, contains('Wi-Fi conectado a Casa'));
      expect(all, contains('memoria al 50 por ciento'));
      expect(all, contains('32 gigas libres de 128'));
    });

    test('la hora y la fecha', () async {
      expect((await assistant.handle(['qué hora es'])).text, 'Son las 10:00 de la mañana.');
      expect((await assistant.handle(['qué día es hoy'])).text, 'Hoy es lunes 7 de diciembre de 2026.');
    });

    test('un recordatorio y una tarea quedan en la agenda', () async {
      final r = await assistant.handle(['recuérdame llamar a mamá mañana a las 9']);
      expect(r.ok, isTrue);
      expect(agenda.reminders.single.title, 'Llamar a mama');
      expect(agenda.reminders.single.at.day, 8);
      final t = await assistant.handle(['anota comprar pan']);
      expect(t.text, 'Anotado: «comprar pan».');
      expect(agenda.tasks.single.title, 'Comprar pan');
    });

    test('se queda con la primera alternativa que entiende', () async {
      final reply = await assistant.handle(['prende la lin terra', 'prende la linterna']);
      expect(reply.text, 'Linterna encendida.');
    });

    test('abrir una sección o una app', () async {
      String? opened = 'nada';
      final apps = FakeInstalledApps([InstalledApp(package: 'com.whatsapp', label: 'WhatsApp', icon: Uint8List(0))]);
      final dock = DockController(MemoryDockStore(), apps);
      addTearDown(dock.dispose);
      final a = VoiceAssistant(VoiceTools(dock: dock), now: () => now);
      final reply = await a.handle(['abre el calendario'], sections: {'calendar': 'Calendar'}, openSection: (id) => opened = id);
      expect(reply.text, 'Abriendo Calendar.');
      expect(opened, 'calendar');
      expect((await a.handle(['abre whatsapp'])).text, 'Abriendo WhatsApp.');
      expect(apps.launched, ['com.whatsapp']);
      expect((await a.handle(['abre la app fantasma'])).ok, isFalse);
    });

    test('el clima: con ciudad lo dice; sin ciudad explica dónde ponerla', () async {
      final weather = WeatherController(_Weather(), MemoryWeatherStore());
      addTearDown(weather.dispose);
      final a = VoiceAssistant(VoiceTools(weather: weather), now: () => now);
      expect((await a.handle(['qué clima hace'])).text, contains('Config → Clima'));
      await weather.setCity('Monterrey');
      final reply = await a.handle(['qué clima hace']);
      expect(reply.text, startsWith('En Monterrey: 22 grados'));
      expect(reply.text, contains('máxima de 27 y mínima de 14'));
    });
  });

  group('el panel de voz', () {
    testWidgets('escucha, contesta en pantalla y en voz alta; «Otra vez» vuelve a escuchar', (tester) async {
      final info = FakeSystemInfo(const SystemStats(battery: 80));
      final system = SystemController(info, every: const Duration(hours: 1));
      addTearDown(system.dispose);
      final speech = FakeSpeechInput(script: const [SpeechPartial('prende'), SpeechFinal(['prende la linterna'])]);
      final speaker = FakeSpeaker();
      final assistant = VoiceAssistant(VoiceTools(system: system), now: () => now);
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: Scaffold(body: Center(child: VoiceButton(assistant: assistant, speech: speech, speaker: speaker))),
      ));
      await tester.tap(find.byKey(const Key('voice-mic')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('voice-panel')), findsOneWidget);
      expect(speech.lastOffline, isTrue);
      expect(find.text('Linterna encendida.'), findsOneWidget);
      expect(speaker.said, ['Linterna encendida.']);
      expect(info.torch, isTrue);

      speech.script = const [SpeechError('no_match')];
      await tester.tap(find.byKey(const Key('voice-again')));
      await tester.pumpAndSettle();
      expect(speech.listens, 2);
      expect(find.text('No te entendí: prueba otra vez.'), findsOneWidget);
      await tester.tap(find.byKey(const Key('voice-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('voice-panel')), findsNothing);
    });

    testWidgets('abrir una sección cierra el panel y la abre', (tester) async {
      String? opened = 'nada';
      final speech = FakeSpeechInput(script: const [SpeechFinal(['abre las notas'])]);
      final speaker = FakeSpeaker();
      final assistant = VoiceAssistant(const VoiceTools(), now: () => now);
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: Center(child: VoiceButton(assistant: assistant, speech: speech, speaker: speaker, sections: const {'notes': 'Notes'}, onSection: (id) => opened = id)),
        ),
      ));
      await tester.tap(find.byKey(const Key('voice-mic')));
      await tester.pumpAndSettle();
      expect(opened, 'notes');
      expect(find.byKey(const Key('voice-panel')), findsNothing);
      expect(speaker.said, ['Abriendo Notes.']);
      await tester.pump(const Duration(seconds: 5));
    });
  });
}
