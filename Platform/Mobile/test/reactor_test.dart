import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/data/dock_store.dart';
import 'package:kyora_mobile/KYORA/data/installed_apps.dart';
import 'package:kyora_mobile/KYORA/data/system_info.dart';
import 'package:kyora_mobile/KYORA/state/dock_controller.dart';
import 'package:kyora_mobile/KYORA/state/system_controller.dart';
import 'package:kyora_mobile/KYORA/theme.dart';
import 'package:kyora_mobile/KYORA/ui/holo/holo_icons.dart';
import 'package:kyora_mobile/KYORA/ui/mobile_shell.dart';

import 'fake_apps.dart';
import 'sections.dart';

void main() {
  late FakeSystemInfo info;
  late SystemController system;
  late DockController dock;

  setUp(() {
    info = FakeSystemInfo(const SystemStats(
      battery: 81,
      charging: true,
      wifi: true,
      bluetooth: false,
      mobileData: true,
      ssid: 'Casa',
      wifiRssi: -52,
      wifiMbps: 433,
      wifiFreq: 5180,
      ip: '192.168.1.20',
      carrier: 'Telcel',
      cellLevel: 3,
      batteryTemp: 31.5,
      ramTotal: 8000,
      ramFree: 2000,
    ));
    system = SystemController(info, every: const Duration(hours: 1));
    dock = DockController(MemoryDockStore(), FakeInstalledApps([app('com.app1', 'App 1')]));
  });

  tearDown(() {
    system.dispose();
    dock.dispose();
  });

  Future<void> open(WidgetTester tester) async {
    useLandscape(tester);
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: MobileShell(
        dock: dock,
        system: system,
        now: () => DateTime(2026, 12, 10, 9, 41),
        sections: [ShellSection(id: 'music', label: 'Music', glyph: HoloGlyph.music, builder: (_) => const Center(child: Text('Pantalla music')))],
      ),
    ));
    await tester.pumpAndSettle();
  }

  /// Mantiene el dedo en la barra de abajo y deja que el reactor termine de abrirse (gira siempre: no se puede esperar a que «se asiente»).
  Future<void> hold(WidgetTester tester, Offset at) async {
    final g = await tester.startGesture(at);
    await tester.pump(const Duration(milliseconds: 400));
    await g.up();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> holdEdge(WidgetTester tester) => hold(tester, tester.getCenter(find.byKey(const Key('app-dock'))));

  testWidgets('mantener un momento cualquier punto de la barra de abajo (icono, esquina o hueco) abre el reactor', (tester) async {
    await open(tester);
    final screen = tester.getRect(find.byKey(MobileShell.screenKey));
    final bar = tester.getRect(find.byKey(const Key('reactor-hold')));
    expect(bar.left, screen.left);
    expect(bar.right, screen.right);
    expect(bar.bottom, screen.bottom);
    // un toque no lo abre
    await tester.tap(find.byKey(const Key('dock-0')));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('reactor')), findsNothing);
    for (final at in [
      tester.getCenter(find.byKey(const Key('dock-0'))), // un icono
      Offset(screen.left + 20, screen.bottom - 20), // la esquina de la izquierda
      Offset(screen.right - 20, screen.bottom - 20), // la de la derecha
      Offset(screen.right - 150, screen.bottom - 30), // el hueco entre la barra y la esquina
    ]) {
      await hold(tester, at);
      expect(find.byKey(const Key('reactor')), findsOneWidget, reason: '$at');
      // un semicírculo pegado al borde derecho, a media altura
      final dial = tester.getRect(find.byKey(const Key('reactor-dial')));
      expect(dial.right, moreOrLessEquals(screen.right, epsilon: 1));
      expect(dial.center.dy, moreOrLessEquals(screen.center.dy, epsilon: 8));
      await tester.tapAt(const Offset(40, 200));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('reactor')), findsNothing);
    }
  });

  testWidgets('enseña la batería en el núcleo y la telemetría que no estaba en el panel de estado', (tester) async {
    await open(tester);
    await holdEdge(tester);
    expect(tester.widget<Text>(find.byKey(const Key('reactor-battery'))).data, '81');
    final telemetry = find.byKey(const Key('reactor-telemetry'));
    for (final text in ['Casa', 'Telcel', 'Señal 3 de 4', '192.168.1.20', '50 %']) {
      expect(find.descendant(of: telemetry, matching: find.textContaining(text)), findsWidgets, reason: text);
    }
    expect(find.descendant(of: telemetry, matching: find.textContaining('31.5 °C')), findsOneWidget);
    expect(find.descendant(of: telemetry, matching: find.textContaining('5 GHz')), findsOneWidget);
  });

  testWidgets('la telemetría es solo texto pegado: sin rayas, cajas ni fondos', (tester) async {
    await open(tester);
    await holdEdge(tester);
    final telemetry = find.byKey(const Key('reactor-telemetry'));
    expect(telemetry, findsOneWidget);
    expect(find.descendant(of: telemetry, matching: find.byType(Divider)), findsNothing);
    expect(find.descendant(of: telemetry, matching: find.byType(DecoratedBox)), findsNothing);
    expect(find.descendant(of: telemetry, matching: find.byType(Container)), findsNothing);
  });

  testWidgets('un Wi-Fi conectado cuyo nombre Android no da sale como «Red conectada», con su IP y un botón para el permiso', (tester) async {
    info.current = const SystemStats(wifi: true, wifiLinked: true, wifiOnline: true, transport: 'wifi', ip: '192.168.1.44', battery: 50);
    await open(tester);
    await holdEdge(tester);
    final telemetry = find.byKey(const Key('reactor-telemetry'));
    expect(find.descendant(of: telemetry, matching: find.textContaining('Red conectada')), findsOneWidget);
    expect(find.descendant(of: telemetry, matching: find.textContaining('192.168.1.44')), findsOneWidget);
    expect(find.descendant(of: telemetry, matching: find.textContaining('permiso de ubicación')), findsOneWidget);
    await tester.tap(find.byKey(const Key('reactor-allow-location')));
    await tester.pump(const Duration(milliseconds: 800));
    expect(info.opened, contains('location'));
  });

  testWidgets('con datos móviles lo dice, y con el Wi-Fi sin salida a internet también', (tester) async {
    info.current = const SystemStats(wifi: true, wifiLinked: true, wifiOnline: false, transport: 'cellular', mobileData: true, carrier: 'Telcel', ssid: 'Casa');
    info.location = true;
    await open(tester);
    await holdEdge(tester);
    final telemetry = find.byKey(const Key('reactor-telemetry'));
    expect(find.descendant(of: telemetry, matching: find.textContaining('Saliendo por datos móviles')), findsOneWidget);
    expect(find.descendant(of: telemetry, matching: find.textContaining('Sin salida a internet')), findsOneWidget);
    expect(find.byKey(const Key('reactor-allow-location')), findsNothing);
  });

  testWidgets('arrastrar el arco de arriba cambia el brillo y el de abajo el volumen', (tester) async {
    await open(tester);
    await holdEdge(tester);
    final dial = tester.getRect(find.byKey(const Key('reactor-dial')));
    final center = Offset(dial.right, dial.center.dy);
    final r = dial.width - 12 - 22; // el radio de los arcos
    Offset at(double degrees) => center + Offset.fromDirection(degrees * 3.141592653589793 / 180, r);

    // brillo: de junto al borde (0 %) hacia la izquierda (100 %)
    final up = await tester.startGesture(at(260));
    await tester.pump();
    await up.moveTo(at(228));
    await tester.pump(const Duration(milliseconds: 100));
    await up.up();
    await tester.pump(const Duration(milliseconds: 100));
    expect(info.opened, contains('brightness'));
    expect(info.knobs!.brightness, closeTo(0.5, 0.05));
    // volumen: igual abajo
    final down = await tester.startGesture(at(100));
    await tester.pump();
    await down.moveTo(at(172));
    await tester.pump(const Duration(milliseconds: 100));
    await down.up();
    await tester.pump(const Duration(milliseconds: 100));
    expect(info.opened, contains('volume'));
    expect(info.knobs!.volume, 15);
  });

  testWidgets('los interruptores abren su panel o encienden la linterna; tocar fuera lo cierra', (tester) async {
    await open(tester);
    await holdEdge(tester);
    await tester.tap(find.byKey(const Key('reactor-wifi')));
    await tester.tap(find.byKey(const Key('reactor-bt')));
    await tester.tap(find.byKey(const Key('reactor-torch')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(info.opened, containsAll(['wifi', 'bluetooth', 'torch-on']));
    await tester.tapAt(const Offset(40, 200));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('reactor')), findsNothing);
  });

  testWidgets('sin permiso para el brillo del sistema lo dice y lleva al ajuste', (tester) async {
    info.knobs = const DeviceControls(volume: 3, volumeMax: 15, brightness: 0.3, canWriteSettings: false);
    await open(tester);
    await holdEdge(tester);
    await tester.tap(find.byKey(const Key('reactor-allow-brightness')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(info.opened, contains('write-settings'));
  });

  testWidgets('la campana de la barra de arriba abre la lista de avisos', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('notice-bell')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('notice-panel')), findsOneWidget);
    expect(find.text('Sin avisos'), findsOneWidget);
  });
}

