import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/data/data_usage.dart';
import 'package:kyora_mobile/KYORA/data/server_stats.dart';
import 'package:kyora_mobile/KYORA/data/system_info.dart';
import 'package:kyora_mobile/KYORA/data/weather_store.dart';
import 'package:kyora_mobile/KYORA/state/cloud_controller.dart';
import 'package:kyora_mobile/KYORA/state/data_usage_controller.dart';
import 'package:kyora_mobile/KYORA/state/presence_beat.dart';
import 'package:kyora_mobile/KYORA/state/server_controller.dart';
import 'package:kyora_mobile/KYORA/state/system_controller.dart';
import 'package:kyora_mobile/KYORA/state/weather_controller.dart';
import 'package:kyora_mobile/KYORA/theme.dart';
import 'package:kyora_mobile/KYORA/ui/config/data_usage_panel.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_admin.dart';
import 'fake_nube.dart';
import 'sections.dart';
import 'weather_test.dart' show FakeWeather;

const wifi = SystemStats(transport: 'wifi', wifiLinked: true, wifi: true, ssid: 'Casa', ip: '192.168.1.20');
const cellular = SystemStats(transport: 'cellular', mobileData: true, wifi: false);

void main() {
  group('el controlador de Uso de datos', () {
    test('con Wi-Fi (o sin saber la red) todo funciona', () {
      final usage = DataUsageController(MemoryDataUsageStore());
      for (final use in DataUse.values) {
        expect(usage.allows(use), isTrue, reason: use.name);
      }
      usage.network(wifi);
      expect(usage.onMobile, isFalse);
      expect(usage.restricted, isFalse);
      usage.network(null);
      expect(usage.restricted, isFalse);
    });

    test('con datos móviles se pausa lo pesado y sigue lo ligero (según lo elegido)', () {
      final usage = DataUsageController(MemoryDataUsageStore())..network(cellular);
      expect(usage.restricted, isTrue);
      expect(usage.allows(DataUse.server), isFalse);
      expect(usage.allows(DataUse.music), isFalse);
      expect(usage.allows(DataUse.presence), isFalse);
      expect(usage.allows(DataUse.claude), isTrue);
      expect(usage.allows(DataUse.weather), isTrue);
      expect(usage.allows(DataUse.sync), isTrue);
      expect(usage.paused, [DataUse.server, DataUse.music, DataUse.presence]);
    });

    test('cada función se puede dejar o pausar, y el ahorro se apaga entero', () async {
      final usage = DataUsageController(MemoryDataUsageStore())..network(cellular);
      await usage.setAllowed(DataUse.server, true);
      await usage.setAllowed(DataUse.weather, false);
      expect(usage.allows(DataUse.server), isTrue);
      expect(usage.allows(DataUse.weather), isFalse);
      await usage.setSaver(false);
      expect(usage.restricted, isFalse);
      expect(usage.allows(DataUse.weather), isTrue);
      expect(usage.paused, isEmpty);
    });

    test('«permitir ahora» deja pasar todo hasta que vuelva el Wi-Fi', () {
      final usage = DataUsageController(MemoryDataUsageStore())..network(cellular);
      usage.allowAllNow();
      expect(usage.allows(DataUse.server), isTrue);
      expect(usage.restricted, isFalse);
      usage.network(wifi);
      usage.network(cellular);
      expect(usage.overridden, isFalse);
      expect(usage.allows(DataUse.server), isFalse);
    });

    test('lo elegido se recuerda en el teléfono', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await PrefsDataUsageStore.open();
      expect(store.saver, isTrue);
      expect(store.allowed(DataUse.server), isFalse);
      await store.setSaver(false);
      await store.setAllowed(DataUse.server, true);
      final again = await PrefsDataUsageStore.open();
      expect(again.saver, isFalse);
      expect(again.allowed(DataUse.server), isTrue);
    });

    test('el estado de red: por dónde sale a internet manda sobre si hay datos «en uso»', () {
      expect(cellular.onMobileData, isTrue);
      expect(wifi.onMobileData, isFalse);
      // un Wi-Fi conectado aunque Android no dé el nombre ni la señal
      expect(const SystemStats(wifiLinked: true).wifiConnected, isTrue);
      expect(const SystemStats(wifiLinked: false, ip: '1.2.3.4').wifiConnected, isFalse);
      expect(const SystemStats(ip: '1.2.3.4').wifiConnected, isTrue);
    });
  });

  group('lo que se pausa con datos móviles', () {
    test('el servidor no mide, la nube no lista y los dos lo dicen', () async {
      final usage = DataUsageController(MemoryDataUsageStore())..network(cellular);
      final backend = FakeServerBackend(statsOf(10, 10));
      final server = ServerController(backend, MemoryServerStore(), gate: usage);
      await server.start();
      expect(backend.calls, 0);
      expect(server.error, DataGate.pausedText);
      final cloud = FakeCloudBackend(const []);
      final files = CloudController(cloud, gate: usage);
      await files.load();
      expect(cloud.lists, 0);
      expect(files.error, DataGate.pausedText);
      expect((await files.upload(name: 'a', mime: 'text/plain', bytes: Uint8List(0))), DataGate.pausedText);
      // al permitirlo, vuelve a funcionar
      usage.allowAllNow();
      await server.measure();
      await files.load();
      expect(backend.calls, 1);
      expect(cloud.lists, 1);
      server.dispose();
      files.dispose();
    });

    test('el clima se queda con el último dato y el latido de presencia no late', () async {
      final usage = DataUsageController(MemoryDataUsageStore())..network(cellular);
      await usage.setAllowed(DataUse.weather, false);
      final weather = FakeWeather();
      final store = MemoryWeatherStore()..city = 'Lima';
      final controller = WeatherController(weather, store, gate: usage);
      await controller.refresh();
      expect(weather.asked, isEmpty);
      usage.network(wifi);
      await controller.refresh();
      expect(weather.asked, ['Lima']);
      final admin = FakeAdminBackend();
      final beat = PresenceBeat(admin, gate: usage);
      usage.network(cellular);
      beat.start();
      await Future<void>.delayed(Duration.zero);
      expect(admin.touches, 0);
      beat.stop();
    });
  });

  group('la pestaña Uso de datos', () {
    testWidgets('dice dónde está conectado, deja elegir cada función y «Permitir ahora»', (tester) async {
      useLandscape(tester);
      final usage = DataUsageController(MemoryDataUsageStore())..network(cellular);
      final system = SystemController(FakeSystemInfo(cellular), every: const Duration(hours: 1));
      addTearDown(system.dispose);
      await system.refresh();
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: Scaffold(body: SingleChildScrollView(child: DataUsagePanel(usage: usage, system: system))),
      ));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const Key('data-network'))).data, 'DATOS MÓVILES');
      expect(find.textContaining('3 funciones en pausa'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('data-use-switch-server')));
      await tester.tap(find.byKey(const Key('data-use-switch-server')));
      await tester.pumpAndSettle();
      expect(usage.allows(DataUse.server), isTrue);
      expect(find.textContaining('2 funciones en pausa'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('data-allow-now')));
      await tester.tap(find.byKey(const Key('data-allow-now')));
      await tester.pumpAndSettle();
      expect(usage.overridden, isTrue);
      expect(find.byKey(const Key('data-pause-again')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('data-saver-switch')));
      await tester.tap(find.byKey(const Key('data-saver-switch')));
      await tester.pumpAndSettle();
      expect(usage.saver, isFalse);
    });
  });
}
