import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/data/control_link.dart';
import 'package:kyora_mobile/models/bridge.dart';
import 'package:kyora_mobile/state/control_controller.dart';
import 'package:kyora_mobile/theme.dart';
import 'package:kyora_mobile/ui/control/arc_keyboard.dart';
import 'package:kyora_mobile/ui/control/arc_layout.dart';
import 'package:kyora_mobile/ui/control/control_section.dart';

import 'fake_control.dart';
import 'sections.dart';

Future<void> settle() => Future<void>.delayed(Duration.zero);

void main() {
  group('la forma del teclado', () {
    for (final page in CharPage.values) {
      test('cada tecla de ${page.name} se encuentra por su centro, sin pisarse y dentro del lienzo', () {
        final layout = ArcLayout.of(page);
        final ids = <String>{};
        for (final k in layout.keys) {
          expect(ids.add(k.id), isTrue, reason: 'id repetido: ${k.id}');
          expect(layout.hit(k.mid)?.id, k.id, reason: '${k.id} no es la que se toca en su centro');
          for (final a in [k.a0, k.a1]) {
            for (final r in [k.r0, k.r1]) {
              final p = k.center + Offset.fromDirection(a, r);
              expect(p.dx, inInclusiveRange(-1, ArcLayout.design.width + 1), reason: k.id);
              expect(p.dy, inInclusiveRange(-1, ArcLayout.design.height + 1), reason: k.id);
            }
          }
        }
        // las filas de caracteres no tocan el abanico de comandos
        for (final k in layout.keys.where((k) => !k.command)) {
          for (final a in [k.a0, k.a1]) {
            for (final r in [k.r0, k.r1]) {
              final hit = layout.hit(k.center + Offset.fromDirection(a, r));
              expect(hit == null || !hit.command, isTrue, reason: '${k.id} pisa ${hit?.id}');
            }
          }
        }
        expect(layout.keys.where((k) => !k.command).length, 48);
      });
    }

    test('la lista abierta queda a la derecha del abanico', () {
      final layout = ArcLayout.of(CharPage.letters);
      for (final k in layout.keys.where((k) => k.command)) {
        expect(layout.panel.contains(k.mid), isFalse, reason: k.id);
      }
      expect(layout.panel.width, greaterThan(380));
    });
  });

  group('la dirección y la clave', () {
    test('salen del latido de la PC', () {
      final pc = DeviceStatus.fromJson({
        'device': 'pc',
        'age_seconds': 3,
        'online': true,
        'info': {
          'state': 'on',
          'lan': {'host': '192.168.1.5', 'port': 47821, 'key': 'abc'},
        },
      });
      expect(pc.lan, const LanAddress(host: '192.168.1.5', port: 47821, key: 'abc'));
      expect(DeviceStatus.fromJson({'device': 'pc', 'info': {'state': 'on'}}).lan, isNull);
      expect(LanAddress.parse({'host': '', 'port': 1, 'key': 'k'}), isNull);
    });

    test('la firma es HMAC-SHA256 en hexadecimal (igual que en la PC)', () async {
      expect(await controlSignature('key', 'The quick brown fox jumps over the lazy dog'), 'f7bc83f430538424b13298e6aa6fb143ef4d59a14946175997479dbc2d1a3cd8');
    });
  });

  group('ControlController', () {
    late FakeControlLink link;
    late ControlController control;
    LanAddress? where = lan;

    setUp(() {
      link = FakeControlLink();
      where = lan;
      control = ControlController(link, address: () => where, retryMax: const Duration(milliseconds: 20));
    });
    tearDown(() => control.dispose());

    test('al abrir la sección se conecta y pide las ventanas', () async {
      control.attach();
      await settle();
      expect(control.status, ControlStatus.online);
      expect(link.attempts.single, lan);
      expect(link.sent, [
        {'t': 'windows'},
      ]);
      link.channel!.receive({'t': 'state', 'volume': 37.6, 'muted': true, 'brightness': null});
      link.channel!.receive(windowsMessage());
      await settle();
      expect((control.volume, control.muted, control.brightness), (38, true, null));
      expect(control.desktops.map((d) => d.windows.length), [2, 1]);
      expect(control.target?.hwnd, 11, reason: 'sin elegir, la ventana con el foco en la PC');
      control.detach();
      await settle();
      expect(link.channel!.closed, isTrue);
      expect(control.status, ControlStatus.idle);
    });

    test('Ctrl convierte la siguiente letra en combinación y se apaga', () async {
      control.attach();
      await settle();
      control.toggleMod(ControlMod.ctrl);
      control.type('C');
      control.type('a');
      control.key('enter');
      control.toggleMod(ControlMod.alt);
      control.key('tab');
      expect(link.sent.skip(1), [
        {
          't': 'key',
          'k': 'c',
          'mods': ['ctrl'],
        },
        {'t': 'text', 's': 'a'},
        {'t': 'key', 'k': 'enter', 'mods': <String>[]},
        {
          't': 'key',
          'k': 'tab',
          'mods': ['alt'],
        },
      ]);
      expect(control.mods, isEmpty);
    });

    test('las teclas de ventana actúan sobre la elegida y la mueven de escritorio', () async {
      control.attach();
      await settle();
      link.channel!.receive(windowsMessage());
      await settle();
      control.choose(control.allWindows.firstWhere((w) => w.hwnd == 21));
      control.closeTarget();
      control.moveTarget(-1);
      control.moveTarget(1);
      control.moveTarget(null);
      control.placeTarget('left');
      expect(link.sent.skip(1), [
        {'t': 'window', 'hwnd': 21, 'do': 'close'},
        {'t': 'window', 'hwnd': 21, 'do': 'move', 'desktop': 0},
        {'t': 'window', 'hwnd': 21, 'do': 'move', 'desktop': 2},
        {'t': 'window', 'hwnd': 21, 'do': 'place', 'where': 'left'},
      ]);
      expect(control.notice, 'Ya está en el último escritorio');
    });

    test('volumen y brillo se ven al momento; sin brillo en la PC, avisa y no manda nada', () async {
      control.attach();
      await settle();
      link.channel!.receive({'t': 'state', 'volume': 98, 'muted': false, 'brightness': null});
      await settle();
      control.changeVolume(4);
      control.changeBrightness(5);
      expect(control.volume, 100);
      expect(link.sent.last, {'t': 'volume', 'delta': 4});
      expect(control.notice, 'Esta pantalla no deja cambiar el brillo');
    });

    test('sin dirección, con la clave mala o sin llegar: lo dice y vuelve a probar', () async {
      where = null;
      control.attach();
      await settle();
      expect(control.status, ControlStatus.noAddress);
      where = lan;
      link.failure = ControlFailure.refused;
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(control.status, ControlStatus.refused);
      link.failure = ControlFailure.unreachable;
      control.retry();
      await settle();
      expect(control.status, ControlStatus.unreachable);
      link.failure = null;
      control.retry();
      await settle();
      expect(control.online, isTrue);
    });

    test('si la PC corta, se reconecta sola', () async {
      control = ControlController(link, address: () => lan, retryMax: const Duration(milliseconds: 20));
      control.attach();
      await settle();
      final first = link.channel!;
      await first.drop();
      await settle();
      expect(control.status, ControlStatus.connecting);
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      expect(control.online, isTrue);
      expect(link.channel, isNot(same(first)));
    });

    test('un aviso de la PC se enseña y se borra solo', () async {
      control.attach();
      await settle();
      link.channel!.receive({'t': 'error', 'message': 'Esa ventana ya no existe'});
      await settle();
      expect(control.notice, 'Esa ventana ya no existe');
    });
  });

  group('la sección', () {
    late FakeControlLink link;
    late ControlController control;

    Future<void> open(WidgetTester tester, {ControlFailure? failure}) async {
      useLandscape(tester, size: const Size(873, 273));
      link = FakeControlLink()..failure = failure;
      control = ControlController(link, address: () => lan);
      await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: ControlSection(control: control))));
      await tester.pump();
      await tester.pump();
    }

    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      control.dispose();
    }

    Future<void> press(WidgetTester tester, String id, {CharPage page = CharPage.letters}) async {
      final box = tester.getRect(find.byKey(const Key('control-keyboard')));
      await tester.tapAt(box.topLeft + ArcKeyboard.centerOf(ArcLayout.of(page), id, box.size)!);
      await tester.pump();
    }

    testWidgets('escribir manda cada tecla al momento (Shift una vez, página de símbolos)', (tester) async {
      await open(tester);
      expect(find.text('EN LÍNEA'), findsOneWidget);
      await press(tester, 'char-h');
      await press(tester, 'key-shift');
      await press(tester, 'char-o');
      await press(tester, 'char-l');
      await press(tester, 'key-space');
      await press(tester, 'key-backspace');
      await press(tester, 'key-page');
      await press(tester, 'char-@', page: CharPage.symbols);
      await press(tester, 'key-enter', page: CharPage.symbols);
      expect(link.sent.skip(1), [
        {'t': 'text', 's': 'h'},
        {'t': 'text', 's': 'O'},
        {'t': 'text', 's': 'l'},
        {'t': 'text', 's': ' '},
        {'t': 'key', 'k': 'backspace', 'mods': <String>[]},
        {'t': 'text', 's': '@'},
        {'t': 'key', 'k': 'enter', 'mods': <String>[]},
      ]);
      await close(tester);
    });

    testWidgets('mantener una vocal escribe su acento', (tester) async {
      await open(tester);
      final box = tester.getRect(find.byKey(const Key('control-keyboard')));
      final at = box.topLeft + ArcKeyboard.centerOf(ArcLayout.of(CharPage.letters), 'char-e', box.size)!;
      final finger = await tester.startGesture(at);
      await tester.pump(const Duration(milliseconds: 450));
      await finger.up();
      await tester.pump();
      expect(link.sent.last, {'t': 'text', 's': 'é'});
      await close(tester);
    });

    testWidgets('VENTANAS abre la lista; elegir una y CERRAR la cierra en la PC; atrás cierra la lista', (tester) async {
      await open(tester);
      link.channel!.receive(windowsMessage(focused: false));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('control-target')), findsOneWidget);
      expect(find.text('sin ventana elegida'), findsOneWidget);
      await press(tester, 'cmd-close');
      expect(link.sent.where((m) => m['t'] == 'window'), isEmpty, reason: 'sin ventana, las teclas de ventana no hacen nada');
      await press(tester, 'cmd-windows');
      expect(find.byKey(const Key('control-windows')), findsOneWidget);
      expect(find.text('MINIMIZADA'), findsOneWidget);
      expect(find.text('OCULTA'), findsOneWidget);
      await tester.tap(find.byKey(const Key('win-21')));
      await tester.pump();
      await press(tester, 'cmd-close');
      expect(link.sent.last, {'t': 'window', 'hwnd': 21, 'do': 'close'});
      await press(tester, 'char-q');
      expect(link.sent.last['t'], 'window', reason: 'con la lista abierta, las letras no están');
      final popped = await tester.binding.handlePopRoute();
      await tester.pump();
      expect(popped, isTrue);
      expect(find.byKey(const Key('control-windows')), findsNothing);
      await close(tester);
    });

    testWidgets('APPS pide la lista y tocar una la abre en la PC', (tester) async {
      await open(tester);
      await press(tester, 'cmd-apps');
      expect(link.sent.last, {'t': 'apps'});
      link.channel!.receive({
        't': 'apps',
        'items': [
          {'id': 'notepad', 'name': 'Bloc de notas'},
          {'id': 'calc', 'name': 'Calculadora'},
        ],
      });
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byKey(const Key('app-calc')));
      await tester.pump();
      expect(link.sent.last, {'t': 'launch', 'id': 'calc'});
      expect(find.text('Abriendo Calculadora'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await close(tester);
    });

    testWidgets('sin llegar a la PC lo explica y no escribe', (tester) async {
      await open(tester, failure: ControlFailure.unreachable);
      expect(find.byKey(const Key('control-offline')), findsOneWidget);
      expect(find.text('SIN CONEXIÓN'), findsOneWidget);
      await press(tester, 'char-a');
      expect(link.channel, isNull);
      await close(tester);
    });
  });
}
