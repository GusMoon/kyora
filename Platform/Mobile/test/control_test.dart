import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/data/control_favorites_store.dart';
import 'package:kyora_mobile/KYORA/data/control_link.dart';
import 'package:kyora_mobile/KYORA/models/bridge.dart';
import 'package:kyora_mobile/KYORA/state/control_controller.dart';
import 'package:kyora_mobile/KYORA/theme.dart';
import 'package:kyora_mobile/KYORA/ui/control/control_section.dart';
import 'package:kyora_mobile/KYORA/ui/control/window_grid.dart';

import 'fake_control.dart';
import 'sections.dart';

Future<void> settle() => Future<void>.delayed(Duration.zero);

void main() {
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

    test('al abrir la sección se conecta y pide las ventanas, el contexto, los niveles y las apps', () async {
      control.attach();
      await settle();
      expect(control.status, ControlStatus.online);
      expect(link.attempts.single, lan);
      expect(link.sent, [
        {'t': 'windows'},
        {'t': 'context'},
        {'t': 'levels'},
        {'t': 'apps'},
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
      expect(link.sent.skip(4), [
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
      control.bringToFront(control.allWindows.firstWhere((w) => w.hwnd == 21));
      control.closeTarget();
      control.moveTarget(-1);
      control.moveTarget(1);
      control.moveTarget(null);
      control.placeTarget('left');
      expect(link.sent.skip(4), [
        {'t': 'window', 'hwnd': 21, 'do': 'focus'},
        {'t': 'window', 'hwnd': 21, 'do': 'close'},
        {'t': 'window', 'hwnd': 21, 'do': 'move', 'desktop': 0},
        {'t': 'window', 'hwnd': 21, 'do': 'move', 'desktop': 2},
        {'t': 'window', 'hwnd': 21, 'do': 'place', 'where': 'left'},
      ]);
      expect(control.notice, 'Ya está en el último escritorio');
    });

    test('el campo del móvil se refleja en la PC como diferencias: borrar lo que sobra y escribir lo nuevo', () async {
      control.attach();
      await settle();
      control.mirror('', 'hola');
      control.mirror('hola', 'holo mundo');
      control.mirror('holo mundo', 'hol');
      control.mirror('hol', 'hol');
      expect(link.sent.skip(4), [
        {'t': 'text', 's': 'hola'},
        {'t': 'key', 'k': 'backspace', 'mods': <String>[]},
        {'t': 'text', 's': 'o mundo'},
        for (var i = 0; i < 7; i++) {'t': 'key', 'k': 'backspace', 'mods': <String>[]},
      ]);
    });

    test('lo que la PC ve se guarda y elegir, hacer una acción y girar la rueda se mandan a la PC', () async {
      control.attach();
      await settle();
      expect(control.context.isGeneric, isTrue);
      link.channel!.receive(browserContext(editable: true));
      await settle();
      final ctx = control.context;
      expect((ctx.name, ctx.kind, ctx.editable), ('Msedge', 'browser', true));
      expect(ctx.groups, ['Pestañas', 'Página']);
      expect(ctx.group('Página').map((i) => i.label), ['Primer resultado', 'Segundo resultado']);
      link.channel!.receive({'t': 'context', 'kind': 7, 'items': 'raro', 'actions': [1]});
      await settle();
      expect(control.context.items, isEmpty, reason: 'un contexto raro no rompe nada');
      link.channel!.receive(browserContext());
      await settle();
      control.pick(control.context.items[2]);
      control.act(control.context.actions.first);
      control.wheel(-3);
      control.wheel(0);
      expect(link.sent.skip(4), [
        {'t': 'ctx_pick', 'id': 'l0'},
        {'t': 'ctx_action', 'id': 'search'},
        {'t': 'wheel', 'dy': -3.0},
      ]);
    });

    test('la cuadrícula manda abrir, seguir el dedo, soltar y cancelar', () async {
      control.attach();
      await settle();
      link.channel!.receive(windowsMessage());
      await settle();
      final w = control.allWindows.firstWhere((w) => w.hwnd == 21);
      control.gridOpen(w);
      control.gridHover(1, 0, 2, 1);
      control.gridDrop(w, 1, 0, 2, 1);
      control.gridCancel();
      expect(link.sent.skip(4), [
        {'t': 'grid', 'do': 'open', 'hwnd': 21, 'cols': 4, 'rows': 3},
        {'t': 'grid', 'do': 'hover', 'c0': 1, 'r0': 0, 'c1': 2, 'r1': 1},
        {'t': 'grid', 'do': 'drop', 'hwnd': 21, 'cols': 4, 'rows': 3, 'c0': 1, 'r0': 0, 'c1': 2, 'r1': 1},
        {'t': 'grid', 'do': 'cancel'},
      ]);
      expect(cellsBetween((3, 2), (1, 0)), (c0: 1, r0: 0, c1: 3, r1: 2));
    });

    test('las favoritas salen primero, se recuerdan y se pueden quitar', () async {
      final store = MemoryControlFavoritesStore()..ids = ['calc'];
      control = ControlController(link, address: () => where, favoritesStore: store);
      control.attach();
      await settle();
      link.channel!.receive({
        't': 'apps',
        'items': [
          {'id': 'notepad', 'name': 'Bloc de notas'},
          {'id': 'calc', 'name': 'Calculadora'},
          {'id': 'paint', 'name': 'Paint'},
        ],
      });
      await settle();
      expect(control.appsFavoritesFirst.map((a) => a.id), ['calc', 'notepad', 'paint']);
      control.toggleFavorite(control.apps.last);
      expect(control.appsFavoritesFirst.map((a) => a.id), ['calc', 'paint', 'notepad']);
      expect(store.ids, ['calc', 'paint']);
      control.toggleFavorite(control.apps.firstWhere((a) => a.id == 'calc'));
      expect(store.ids, ['paint']);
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

  group('los niveles, el escritorio y el dial', () {
    late FakeControlLink link;
    late ControlController control;

    setUp(() async {
      link = FakeControlLink();
      control = ControlController(link, address: () => lan);
      control.attach();
      await settle();
    });
    tearDown(() => control.dispose());

    test('la PC describe sus niveles y el móvil los guarda en orden', () async {
      expect(control.levels.isEmpty, isTrue);
      link.channel!.receive(levelsMessage());
      await settle();
      expect(control.levels.items.map((l) => l.word), ['Básico', 'Chat', 'Archivos', 'Ajustes']);
      expect(control.levels.level(2)!.cards.map((c) => c.key), ['images', 'audio', 'video', 'docs', 'folders']);
      expect(control.levels.quick.map((q) => q.key), ['wifi', 'bluetooth', 'search', 'wallpaper', 'power']);
      expect(control.levels.sections.length, 5);
      link.channel!.receive({'t': 'levels', 'items': 'raro', 'quick': 3});
      await settle();
      expect(control.levels.isEmpty, isTrue, reason: 'unos niveles raros no rompen nada');
    });

    test('abrir un nivel, pulsar un botón de su detalle y cerrarlo se mandan a la PC', () async {
      control.openLevel(2, 'audio');
      expect(control.openedLevel, 2);
      control.deskAct('action:wifi');
      control.closeLevel();
      expect(control.openedLevel, isNull);
      control.openLevel(0);
      expect(link.sent.skip(4), [
        {'t': 'desk', 'do': 'open', 'level': 2, 'card': 'audio'},
        {'t': 'desk', 'do': 'act', 'key': 'action:wifi'},
        {'t': 'desk', 'do': 'close'},
        {'t': 'desk', 'do': 'open', 'level': 0},
      ]);
    });

    test('las secciones se ven al momento y se mandan; la PC confirma con su estado', () async {
      control.loadSections();
      link.channel!.receive({
        't': 'sections',
        'on': {'music': true, 'chat': false},
      });
      await settle();
      expect(control.sections, {'music': true, 'chat': false});
      control.setSection('music', false);
      expect(control.sections['music'], isFalse);
      expect(link.sent.skip(4), [
        {'t': 'sections'},
        {'t': 'section', 'key': 'music', 'on': false},
      ]);
    });

    test('el dial mueve la rueda, el volumen o el brillo según su modo; el centro cambia de modo', () async {
      link.channel!.receive({'t': 'state', 'volume': 50, 'muted': false, 'brightness': 70});
      await settle();
      control.turnDial(3);
      expect(link.sent.last, {'t': 'wheel', 'dy': -3.0}, reason: 'girar hacia las agujas del reloj desplaza hacia abajo');
      control.cycleDial();
      expect(control.dialMode, DialMode.volume);
      control.turnDial(2);
      expect(link.sent.last, {'t': 'volume', 'delta': 4});
      expect(control.volume, 54);
      control.cycleDial();
      expect(control.dialMode, DialMode.brightness);
      control.turnDial(-1);
      expect(link.sent.last, {'t': 'brightness', 'delta': -3});
      control.cycleDial();
      expect(control.dialMode, DialMode.scroll);
    });

    test('sin brillo en la pantalla, el dial se salta ese modo', () async {
      link.channel!.receive({'t': 'state', 'volume': 50, 'muted': false, 'brightness': null});
      await settle();
      control.cycleDial();
      control.cycleDial();
      expect(control.dialMode, DialMode.scroll);
    });

    test('el contexto trae los botones del programa, si piden escribir y los comunes', () async {
      link.channel!.receive(codeContext());
      await settle();
      final ctx = control.context;
      expect(ctx.actions.map((a) => (a.id, a.type)), [('new', false), ('open_folder', false), ('quick_open', true)]);
      expect(ctx.common.map((a) => a.id), ['c_copy', 'c_paste']);
      expect(ctx.items, isEmpty);
    });
  });

  group('la consola', () {
    late FakeControlLink link;
    late ControlController control;
    late MemoryControlFavoritesStore favorites;

    Future<void> open(WidgetTester tester, {ControlFailure? failure, bool ready = true}) async {
      useLandscape(tester, size: const Size(840, 330));
      link = FakeControlLink()..failure = failure;
      favorites = MemoryControlFavoritesStore();
      control = ControlController(link, address: () => lan, favoritesStore: favorites);
      await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: PcConsole(control: control))));
      await tester.pump();
      await tester.pump();
      if (ready && failure == null) {
        link.channel!.receive(levelsMessage());
        link.channel!.receive(windowsMessage());
        link.channel!.receive({'t': 'state', 'volume': 40, 'muted': false, 'brightness': 70});
        await tester.pump();
        await tester.pump();
      }
    }

    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      control.dispose();
    }

    List<Map<String, Object?>> sentAfterConnect() => link.sent.skip(4).toList();
    List<Map<String, Object?>> desk() => link.sent.where((m) => m['t'] == 'desk').toList();

    testWidgets('INICIO: los 4 niveles, Buscar, 5 favoritas libres y lo básico de las ventanas, ya conectada', (tester) async {
      await open(tester);
      expect(find.text('EN LÍNEA'), findsOneWidget);
      for (final word in ['Básico', 'Chat', 'Archivos', 'Ajustes']) {
        expect(find.text(word), findsOneWidget, reason: word);
      }
      expect(find.text('CPU-04'.toUpperCase()), findsOneWidget, reason: 'el código del nivel en la torre');
      expect(find.byKey(const Key('home-search')), findsOneWidget);
      expect(find.text('+ Favorita'), findsNWidgets(5));
      for (final k in ['win-min', 'win-max', 'win-left', 'win-right', 'win-close']) {
        expect(find.byKey(Key(k)), findsOneWidget, reason: k);
      }
      expect(find.byKey(const Key('tab-app')), findsNothing, reason: 'sin programa delante no hay pestaña de programa');
      expect(find.byKey(const Key('control-dial')), findsOneWidget);
      expect(find.byKey(const Key('control-type-field')), findsOneWidget);
      // las filas: niveles arriba, favoritas en medio, ventanas abajo
      final y = [for (final k in ['level-0', 'fav-empty-0', 'win-min']) tester.getTopLeft(find.byKey(Key(k))).dy];
      expect(y[0], lessThan(y[1]));
      expect(y[1], lessThan(y[2]));
      await close(tester);
    });

    testWidgets('lo básico de las ventanas actúa sobre la que está al frente en la PC', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('win-close')));
      await tester.tap(find.byKey(const Key('win-left')));
      expect(sentAfterConnect(), [
        {'t': 'window', 'hwnd': 11, 'do': 'close'},
        {'t': 'window', 'hwnd': 11, 'do': 'place', 'where': 'left'},
      ]);
      link.channel!.receive(windowsMessage(focused: false));
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byKey(const Key('win-max')));
      expect(sentAfterConnect().length, 2, reason: 'sin ventana, los botones de ventana no hacen nada');
      await close(tester);
    });

    testWidgets('tocar un nivel lo abre en la PC y enseña sus tarjetas; elegir una la elige allá; «‹ Inicio» lo cierra', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('level-2')));
      await tester.pump();
      expect(desk().last, {'t': 'desk', 'do': 'open', 'level': 2, 'card': 'images'});
      for (final card in ['images', 'audio', 'video', 'docs', 'folders']) {
        expect(find.byKey(Key('card-$card')), findsOneWidget, reason: card);
      }
      expect(find.byKey(const Key('home-grid')), findsNothing);
      await tester.tap(find.byKey(const Key('card-audio')));
      await tester.pump();
      expect(desk().last, {'t': 'desk', 'do': 'open', 'level': 2, 'card': 'audio'});
      await tester.tap(find.byKey(const Key('level-back')));
      await tester.pump();
      expect(desk().last, {'t': 'desk', 'do': 'close'});
      expect(find.byKey(const Key('home-grid')), findsOneWidget);
      await close(tester);
    });

    testWidgets('«atrás» cierra el nivel antes de salir de Control', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('level-1')));
      await tester.pump();
      expect(find.byKey(const Key('card-claude')), findsOneWidget);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pump();
      expect(find.byKey(const Key('home-grid')), findsOneWidget);
      expect(desk().last, {'t': 'desk', 'do': 'close'});
      await close(tester);
    });

    testWidgets('Básico → Accesos del equipo: Wi-Fi, Bluetooth, Buscar, Fondos y Energía se pulsan desde el móvil', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('level-0')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('card-quick')));
      await tester.pump();
      expect(find.byKey(const Key('quick-wifi')), findsOneWidget);
      await tester.tap(find.byKey(const Key('quick-bluetooth')));
      await tester.tap(find.byKey(const Key('quick-power')));
      await tester.tap(find.byKey(const Key('card-music')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('open-music')));
      expect(sentAfterConnect().map((m) => m['key']).whereType<String>().toList(), ['action:bluetooth', 'action:power', 'open:music']);
      await close(tester);
    });

    testWidgets('Ajustes → Secciones: un interruptor por sección de Kyora, con su estado en la PC', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('level-3')));
      await tester.pump();
      expect(desk().first, {'t': 'desk', 'do': 'open', 'level': 3, 'card': 'sections'});
      expect(link.sent.where((m) => m['t'] == 'sections'), isNotEmpty, reason: 'pide el estado al abrir el nivel');
      link.channel!.receive({
        't': 'sections',
        'on': {'music': true, 'notes': true, 'chat': false, 'server': true, 'files': true},
      });
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('sections-list')), findsOneWidget);
      expect(tester.widget<Switch>(find.byKey(const Key('section-music'))).value, isTrue);
      await tester.scrollUntilVisible(find.byKey(const Key('section-chat')), 40, scrollable: find.descendant(of: find.byKey(const Key('sections-list')), matching: find.byType(Scrollable)));
      await tester.pump();
      expect(tester.widget<Switch>(find.byKey(const Key('section-chat'))).value, isFalse);
      await tester.tap(find.byKey(const Key('section-chat')));
      await tester.pump();
      expect(link.sent.last, {'t': 'section', 'key': 'chat', 'on': true});
      await close(tester);
    });

    testWidgets('las favoritas son botones de INICIO; abrir una lleva a la pestaña del programa y sus botones', (tester) async {
      await open(tester);
      favorites.ids = ['code'];
      control = control; // (el almacén se leyó al crear el controlador: se marca por el propio controlador)
      link.channel!.receive({
        't': 'apps',
        'items': [
          {'id': 'code', 'name': 'Visual Studio Code'},
          {'id': 'calc', 'name': 'Calculadora'},
        ],
      });
      await tester.pump();
      control.toggleFavorite(control.apps.first);
      await tester.pump();
      expect(find.text('Visual Studio Code'), findsOneWidget);
      expect(find.text('+ Favorita'), findsNWidgets(4));
      await tester.tap(find.byKey(const Key('fav-tile-code')));
      await tester.pump();
      expect(link.sent.last, {'t': 'launch', 'id': 'code'});
      // la PC pone el programa delante: el móvil pasa a su pestaña
      link.channel!.receive(codeContext());
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('tab-app')), findsOneWidget);
      expect(find.text('CODE'), findsWidgets);
      expect(find.byKey(const Key('action-open_folder')), findsOneWidget);
      expect(find.byKey(const Key('action-c_copy')), findsOneWidget, reason: 'los comunes, abajo');
      await tester.tap(find.byKey(const Key('action-open_folder')));
      await tester.tap(find.byKey(const Key('action-c_copy')));
      expect(link.sent.skip(link.sent.length - 2), [
        {'t': 'ctx_action', 'id': 'open_folder'},
        {'t': 'ctx_action', 'id': 'c_copy'},
      ]);
      await tester.pump(const Duration(seconds: 5));
      await close(tester);
    });

    testWidgets('un botón que pide escribir (Ir a archivo) abre el campo de texto; lo tecleado se ve en la PC', (tester) async {
      await open(tester);
      link.channel!.receive(codeContext());
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byKey(const Key('tab-app')));
      await tester.pump();
      FocusNode field() => tester.widget<TextField>(find.byKey(const Key('control-type-field'))).focusNode!;
      expect(field().hasFocus, isFalse);
      await tester.tap(find.byKey(const Key('action-quick_open')));
      await tester.pump();
      expect(link.sent.last, {'t': 'ctx_action', 'id': 'quick_open'});
      expect(field().hasFocus, isTrue);
      await tester.enterText(find.byKey(const Key('control-type-field')), 'main');
      await tester.enterText(find.byKey(const Key('control-type-field')), 'mai');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pump();
      expect(link.sent.skip(link.sent.length - 3), [
        {'t': 'text', 's': 'main'},
        {'t': 'key', 'k': 'backspace', 'mods': <String>[]},
        {'t': 'key', 'k': 'enter', 'mods': <String>[]},
      ]);
      await close(tester);
    });

    testWidgets('el navegador: pestañas y resultados a la izquierda, sus botones a la derecha; Buscar abre el teclado si la PC deja el cursor en la barra', (tester) async {
      await open(tester);
      link.channel!.receive(browserContext());
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byKey(const Key('tab-app')));
      await tester.pump();
      expect(find.text('PESTAÑAS'), findsOneWidget);
      expect(find.text('Primer resultado'), findsOneWidget);
      expect(tester.getRect(find.byKey(const Key('ctx-l0'))).right, lessThan(tester.getRect(find.byKey(const Key('action-search'))).left));
      await tester.tap(find.byKey(const Key('ctx-l1')));
      expect(link.sent.last, {'t': 'ctx_pick', 'id': 'l1'});
      FocusNode field() => tester.widget<TextField>(find.byKey(const Key('control-type-field'))).focusNode!;
      await tester.tap(find.byKey(const Key('action-back')));
      link.channel!.receive(browserContext(editable: true));
      await tester.pump();
      await tester.pump();
      expect(field().hasFocus, isTrue, reason: 'la PC dejó el cursor en una caja de texto tras pedirlo desde el móvil');
      link.channel!.receive(browserContext());
      await tester.pump();
      await tester.pump();
      expect(field().hasFocus, isFalse, reason: 'la PC dejó la caja de texto');
      await close(tester);
    });

    testWidgets('el dial: girar el dedo alrededor mueve la rueda de la PC; tocar el centro cambia a volumen', (tester) async {
      await open(tester);
      final box = tester.getRect(find.byKey(const Key('control-dial')));
      final center = box.center;
      final r = (box.shortestSide / 2) * 0.8;
      final finger = await tester.startGesture(center + Offset(r, 0));
      for (var i = 1; i <= 14; i++) {
        await finger.moveTo(center + Offset.fromDirection(i * 0.15, r)); // en el sentido de las agujas del reloj
        await tester.pump(const Duration(milliseconds: 10));
      }
      await finger.up();
      await tester.pump(const Duration(seconds: 2));
      final wheels = link.sent.where((m) => m['t'] == 'wheel').map((m) => m['dy'] as double).toList();
      expect(wheels, isNotEmpty);
      expect(wheels.every((d) => d < 0), isTrue, reason: 'hacia las agujas del reloj desplaza hacia abajo');
      expect(control.dialMode, DialMode.scroll);
      await tester.tapAt(center);
      await tester.pump();
      expect(control.dialMode, DialMode.volume);
      await close(tester);
    });

    testWidgets('Esc, Tab y Enter bajo el dial', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('dial-esc')));
      await tester.tap(find.byKey(const Key('dial-tab')));
      await tester.tap(find.byKey(const Key('dial-enter')));
      expect(sentAfterConnect().map((m) => m['k']), ['esc', 'tab', 'enter']);
      await close(tester);
    });

    testWidgets('VENTANAS: tocar una la trae al frente; mantenerla abre la cuadrícula en vivo y soltar la acomoda', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('tab-windows')));
      await tester.pump();
      expect(find.text('MINIMIZADA'), findsOneWidget);
      expect(find.text('OCULTA'), findsOneWidget);
      await tester.tap(find.byKey(const Key('win-21')));
      await tester.pump();
      expect(link.sent.last, {'t': 'window', 'hwnd': 21, 'do': 'focus'});
      await tester.tap(find.byKey(const Key('wb-close')));
      expect(link.sent.last, {'t': 'window', 'hwnd': 21, 'do': 'close'});
      await tester.longPress(find.byKey(const Key('win-21')));
      await tester.pump();
      expect(find.byKey(const Key('window-grid')), findsOneWidget);
      expect(link.sent.last, {'t': 'grid', 'do': 'open', 'hwnd': 21, 'cols': 4, 'rows': 3});
      final box = tester.getRect(find.byKey(const Key('window-grid')));
      final w = box.width < box.height * 16 / 9 ? box.width : box.height * 16 / 9;
      final area = Rect.fromCenter(center: box.center, width: w, height: w * 9 / 16);
      Offset cell(int c, int r) => Offset(area.left + area.width * (c + 0.5) / 4, area.top + area.height * (r + 0.5) / 3);
      final finger = await tester.startGesture(cell(0, 0));
      await finger.moveTo(cell(1, 0));
      await finger.moveTo(cell(1, 1));
      await finger.up();
      await tester.pump();
      final grid = link.sent.where((m) => m['t'] == 'grid').toList();
      expect(grid.sublist(1), [
        {'t': 'grid', 'do': 'hover', 'c0': 0, 'r0': 0, 'c1': 0, 'r1': 0},
        {'t': 'grid', 'do': 'hover', 'c0': 0, 'r0': 0, 'c1': 1, 'r1': 0},
        {'t': 'grid', 'do': 'hover', 'c0': 0, 'r0': 0, 'c1': 1, 'r1': 1},
        {'t': 'grid', 'do': 'drop', 'hwnd': 21, 'cols': 4, 'rows': 3, 'c0': 0, 'r0': 0, 'c1': 1, 'r1': 1},
      ]);
      expect(find.byKey(const Key('window-grid')), findsNothing);
      await close(tester);
    });

    testWidgets('cancelar la cuadrícula cierra la de la PC sin mover nada', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('tab-windows')));
      await tester.pump();
      await tester.longPress(find.byKey(const Key('win-11')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('grid-cancel')));
      await tester.pump();
      expect(link.sent.last, {'t': 'grid', 'do': 'cancel'});
      expect(link.sent.where((m) => m['do'] == 'drop'), isEmpty);
      await close(tester);
    });

    testWidgets('APPS: la lista con estrellas marca favoritas y las favoritas salen primero', (tester) async {
      await open(tester);
      link.channel!.receive({
        't': 'apps',
        'items': [
          {'id': 'notepad', 'name': 'Bloc de notas'},
          {'id': 'calc', 'name': 'Calculadora'},
        ],
      });
      await tester.pump();
      await tester.tap(find.byKey(const Key('tab-apps')));
      await tester.pump();
      expect(find.text('FAVORITAS'), findsNothing);
      await tester.tap(find.byKey(const Key('fav-calc')));
      await tester.pump();
      expect(favorites.ids, ['calc']);
      expect(find.text('FAVORITAS'), findsOneWidget);
      expect(tester.getTopLeft(find.byKey(const Key('app-calc'))).dy, lessThan(tester.getTopLeft(find.byKey(const Key('app-notepad'))).dy));
      await tester.tap(find.byKey(const Key('app-notepad')));
      expect(link.sent.last, {'t': 'launch', 'id': 'notepad'});
      await tester.pump(const Duration(seconds: 5));
      await close(tester);
    });

    testWidgets('TECLAS: las flechas y Ctrl/Alt', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('tab-keys')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('key-ctrl')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('key-left')));
      await tester.pump();
      expect(link.sent.last, {
        't': 'key',
        'k': 'left',
        'mods': ['ctrl'],
      });
      await close(tester);
    });

    testWidgets('sin llegar a la PC lo explica y no manda nada', (tester) async {
      await open(tester, failure: ControlFailure.unreachable);
      expect(find.byKey(const Key('control-offline')), findsOneWidget);
      expect(find.text('SIN CONEXIÓN'), findsOneWidget);
      expect(link.channel, isNull);
      await close(tester);
    });
  });
}
