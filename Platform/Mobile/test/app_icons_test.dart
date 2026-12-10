import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/data/app_divisions_store.dart';
import 'package:kyora_mobile/data/app_icons_store.dart';
import 'package:kyora_mobile/data/dock_store.dart';
import 'package:kyora_mobile/data/installed_apps.dart';
import 'package:kyora_mobile/models/profile.dart';
import 'package:kyora_mobile/state/app_divisions_controller.dart';
import 'package:kyora_mobile/state/app_icons_controller.dart';
import 'package:kyora_mobile/state/dock_controller.dart';
import 'package:kyora_mobile/state/music_controller.dart';
import 'package:kyora_mobile/theme.dart';
import 'package:kyora_mobile/ui/config/config_section.dart';
import 'package:kyora_mobile/ui/holo/app_icon_view.dart';
import 'package:kyora_mobile/ui/holo/holo_app_icon.dart';
import 'package:kyora_mobile/ui/holo/holo_pack.dart';
import 'package:kyora_mobile/ui/mobile_shell.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_apps.dart';
import 'music_test.dart' show FakeMusicBackend, FakeSaver, MemoryMusicStore;
import 'sections.dart';

void main() {
  group('el paquete de iconos', () {
    test('hay 45, cada uno con nombre y categoría propios', () {
      expect(PackGlyph.values.length, 45);
      expect({for (final g in PackGlyph.values) g.id}.length, 45);
      expect({for (final g in PackGlyph.values) g.label}.length, 45);
      expect(PackGlyph.values.every((g) => g.label.isNotEmpty && g.category.isNotEmpty), isTrue);
      expect(PackGlyph.values.map((g) => g.category).toSet().length, greaterThanOrEqualTo(6));
      expect(PackGlyph.byId('camera'), PackGlyph.camera);
      expect(PackGlyph.byId('no-existe'), isNull);
    });

    test('cada dibujo existe y cabe en la cuadrícula de 24 (con 1 de margen)', () {
      for (final g in PackGlyph.values) {
        final shape = packShape(g);
        final stroke = shape.stroke.getBounds();
        final bounds = shape.fill == null ? stroke : stroke.expandToInclude(shape.fill!.getBounds());
        expect(bounds.isEmpty, isFalse, reason: g.id);
        expect(bounds.left, greaterThanOrEqualTo(1.0), reason: g.id);
        expect(bounds.top, greaterThanOrEqualTo(1.0), reason: g.id);
        expect(bounds.right, lessThanOrEqualTo(23.0), reason: g.id);
        expect(bounds.bottom, lessThanOrEqualTo(23.0), reason: g.id);
        expect(bounds.width, greaterThanOrEqualTo(8), reason: g.id); // no es una rayita
        expect(bounds.height, greaterThanOrEqualTo(8), reason: g.id);
      }
    });

    testWidgets('todos se pintan sin fallar y a cualquier tamaño', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: Scaffold(body: Wrap(children: [for (final g in PackGlyph.values) ...[HoloPackIcon(g, size: 20), HoloPackIcon(g, size: 64)]])),
      ));
      expect(find.byType(HoloPackIcon), findsNWidgets(90));
      expect(tester.takeException(), isNull);
    });
  });

  group('qué icono le va a cada app', () {
    final cases = <(String, String, PackGlyph)>[
      ('com.google.android.dialer', 'Teléfono', PackGlyph.phone),
      ('com.whatsapp', 'WhatsApp', PackGlyph.messages),
      ('com.google.android.apps.messaging', 'Mensajes', PackGlyph.messages),
      ('com.google.android.gm', 'Gmail', PackGlyph.mail),
      ('com.android.chrome', 'Chrome', PackGlyph.browser),
      ('com.google.android.apps.maps', 'Maps', PackGlyph.maps),
      ('com.android.camera2', 'Cámara', PackGlyph.camera),
      ('com.google.android.apps.photos', 'Fotos', PackGlyph.photos),
      ('com.google.android.youtube', 'YouTube', PackGlyph.streaming),
      ('com.spotify.music', 'Spotify', PackGlyph.music),
      ('com.instagram.android', 'Instagram', PackGlyph.social),
      ('com.android.settings', 'Ajustes', PackGlyph.settings),
      ('com.google.android.calculator', 'Calculadora', PackGlyph.calculator),
      ('com.bancolombia.app', 'Mi Banco', PackGlyph.bank),
      ('com.mojang.minecraftpe', 'Minecraft', PackGlyph.games),
      ('com.android.vending', 'Play Store', PackGlyph.store),
      ('com.rare.thing', 'Zzz', PackGlyph.generic),
    ];
    for (final (package, label, expected) in cases) {
      test('$label → ${expected.label}', () => expect(AppIconsController.suggest(package, label), expected));
    }

    test('una palabra corta solo vale entera: «edge» no es «knowledge»', () {
      expect(AppIconsController.suggest('com.x.knowledge', 'Knowledge'), PackGlyph.generic);
      expect(AppIconsController.suggest('com.microsoft.emmx', 'Edge'), PackGlyph.browser);
    });
  });

  group('lo que se recuerda', () {
    test('elegir, quitar uno, quitar todos y «el paquete en todas»', () async {
      final store = MemoryAppIconsStore();
      final icons = AppIconsController(store);
      expect(icons.glyphFor('com.whatsapp', 'WhatsApp'), isNull); // sin elegir y sin «en todas»: el suyo
      await icons.set('com.whatsapp', PackGlyph.social);
      expect(icons.glyphFor('com.whatsapp', 'WhatsApp'), PackGlyph.social);
      expect(icons.isCustom('com.whatsapp'), isTrue);
      expect(store.data.chosen, {'com.whatsapp': 'social'});
      await icons.setSuggestAll(true);
      expect(icons.glyphFor('com.whatsapp', 'WhatsApp'), PackGlyph.social); // lo elegido manda sobre lo sugerido
      expect(icons.glyphFor('com.android.chrome', 'Chrome'), PackGlyph.browser);
      await icons.clear('com.whatsapp');
      expect(icons.glyphFor('com.whatsapp', 'WhatsApp'), PackGlyph.messages);
      await icons.set('a', PackGlyph.cloud);
      await icons.set('b', PackGlyph.clock);
      await icons.clearAll();
      expect(icons.chosen, isEmpty);
      expect(icons.suggestAll, isTrue); // quitar los elegidos no apaga «en todas»
    });

    test('se guarda en el teléfono; un texto roto o un icono que ya no existe no rompen nada', () async {
      SharedPreferences.setMockInitialValues({});
      final first = AppIconsController(await PrefsAppIconsStore.open());
      await first.set('com.whatsapp', PackGlyph.social);
      await first.setSuggestAll(true);
      final again = AppIconsController(await PrefsAppIconsStore.open());
      expect(again.chosen, {'com.whatsapp': PackGlyph.social});
      expect(again.suggestAll, isTrue);
      SharedPreferences.setMockInitialValues({PrefsAppIconsStore.key: '{roto'});
      expect(AppIconsController(await PrefsAppIconsStore.open()).chosen, isEmpty);
      SharedPreferences.setMockInitialValues({PrefsAppIconsStore.key: '{"com.x":"icono-viejo"}'});
      final old = AppIconsController(await PrefsAppIconsStore.open());
      expect(old.chosen, isEmpty);
      expect(old.glyphFor('com.x', 'X'), isNull);
    });
  });

  group('el icono en pantalla', () {
    final whatsapp = app('com.whatsapp', 'WhatsApp');

    Future<AppIconsController> show(WidgetTester tester, {AppIconsController? icons, bool scope = true}) async {
      final c = icons ?? AppIconsController(MemoryAppIconsStore());
      Widget view = Builder(builder: (context) => AppIconView(package: whatsapp.package, label: whatsapp.label, bytes: whatsapp.icon, size: 44));
      if (scope) view = AppIconsScope(notifier: c, child: view);
      await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: Center(child: view))));
      return c;
    }

    testWidgets('sin elegir enseña el de siempre; al elegir uno cambia al momento; al quitarlo vuelve', (tester) async {
      final icons = await show(tester);
      expect(find.byType(HoloAppIcon), findsOneWidget);
      expect(find.byType(PackTile), findsNothing);
      await tester.runAsync(() => icons.set('com.whatsapp', PackGlyph.social));
      await tester.pump();
      expect(find.byType(PackTile), findsOneWidget);
      expect(tester.widget<PackTile>(find.byType(PackTile)).glyph, PackGlyph.social);
      expect(find.byType(HoloAppIcon), findsNothing);
      await tester.runAsync(() => icons.clear('com.whatsapp'));
      await tester.pump();
      expect(find.byType(HoloAppIcon), findsOneWidget);
    });

    testWidgets('con «el paquete en todas» enseña el sugerido; sin el alcance de los iconos, siempre el de siempre', (tester) async {
      final icons = AppIconsController(MemoryAppIconsStore(const AppIconsData(suggestAll: true)));
      await show(tester, icons: icons);
      expect(tester.widget<PackTile>(find.byType(PackTile)).glyph, PackGlyph.messages);
      await show(tester, scope: false);
      expect(find.byType(HoloAppIcon), findsOneWidget);
    });
  });

  group('cambiar el icono desde la app', () {
    late FakeInstalledApps apps;
    late DockController dock;
    late AppDivisionsController divisions;
    late AppIconsController icons;

    setUp(() {
      apps = FakeInstalledApps([app('com.whatsapp', 'WhatsApp'), app('com.android.chrome', 'Chrome'), app('com.zeta', 'Zeta')]);
      dock = DockController(MemoryDockStore(), apps);
      divisions = AppDivisionsController(MemoryAppDivisionsStore());
      icons = AppIconsController(MemoryAppIconsStore());
    });

    tearDown(() {
      dock.dispose();
      divisions.dispose();
      icons.dispose();
    });

    Future<void> openShell(WidgetTester tester) async {
      useLandscape(tester);
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        builder: (context, child) => AppIconsScope(notifier: icons, child: child!),
        home: MobileShell(dock: dock, divisions: divisions, sections: const []),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('en la cuadrícula: menú de la app → «Cambiar icono…» → un icono del paquete', (tester) async {
      await openShell(tester);
      await swipeUp(tester);
      expect(find.byType(PackTile), findsNothing);
      await tester.longPress(find.byKey(const Key('app-com.whatsapp')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cambiar icono…'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('icon-picker')), findsOneWidget);
      expect(find.text('Icono original'), findsOneWidget);
      final list = find.descendant(of: find.byKey(const Key('icon-picker')), matching: find.byType(Scrollable));
      for (final key in ['icon-pick-phone', 'icon-pick-camera', 'icon-pick-generic']) {
        await tester.scrollUntilVisible(find.byKey(Key(key)), 120, scrollable: list.first);
        expect(find.byKey(Key(key)), findsOneWidget, reason: key);
      }
      await tester.scrollUntilVisible(find.byKey(const Key('icon-pick-games')), -120, scrollable: list.first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('icon-pick-games')));
      await tester.pumpAndSettle();
      expect(icons.chosen, {'com.whatsapp': PackGlyph.games});
      expect(find.byKey(const Key('icon-picker')), findsNothing);
      expect(find.descendant(of: find.byKey(const Key('app-com.whatsapp')), matching: find.byType(PackTile)), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('app-com.android.chrome')), matching: find.byType(PackTile)), findsNothing); // las demás, igual
    });

    testWidgets('el selector tiene «Sugerido» y «Original»', (tester) async {
      await openShell(tester);
      await swipeUp(tester);
      await tester.longPress(find.byKey(const Key('app-com.android.chrome')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cambiar icono…'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('icon-suggested')));
      await tester.pumpAndSettle();
      expect(icons.chosen['com.android.chrome'], PackGlyph.browser);
      expect(find.text('Icono: Navegador'), findsOneWidget);
      await tester.tap(find.byKey(const Key('icon-original')));
      await tester.pumpAndSettle();
      expect(icons.chosen, isEmpty);
    });

    testWidgets('en la barra de abajo: mantener un lugar con una app ofrece cambiar el icono, y lo cambia', (tester) async {
      await dock.setSlot(0, 'com.whatsapp');
      await openShell(tester);
      await tester.longPress(find.byKey(const Key('dock-0')));
      await tester.pumpAndSettle();
      expect(find.text('Cambiar de app…'), findsOneWidget);
      expect(find.text('Dejar el lugar vacío'), findsOneWidget);
      await tester.tap(find.text('Cambiar icono…'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('icon-pick-messages')), findsOneWidget);
      await tester.tap(find.byKey(const Key('icon-pick-messages')));
      await tester.pumpAndSettle();
      expect(icons.chosen, {'com.whatsapp': PackGlyph.messages});
      expect(find.descendant(of: find.byKey(const Key('dock-0')), matching: find.byType(PackTile)), findsOneWidget);
    });

    testWidgets('mantener un lugar vacío de la barra sigue yendo a elegir app', (tester) async {
      await openShell(tester);
      await tester.longPress(find.byKey(const Key('dock-5')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('apps-picker')), findsOneWidget);
    });
  });

  testWidgets('Config › Iconos: usar el paquete en todas y quitar lo elegido', (tester) async {
    useLandscape(tester);
    final icons = AppIconsController(MemoryAppIconsStore(const AppIconsData(chosen: {'com.x': 'cloud', 'com.y': 'clock'})));
    final music = MusicController(FakeMusicBackend(), MemoryMusicStore(since: DateTime.utc(2026, 10, 1)), FakeSaver());
    addTearDown(music.dispose);
    addTearDown(icons.dispose);
    await tester.runAsync(music.start);
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: AppIconsScope(
        notifier: icons,
        child: Scaffold(body: ConfigSection(music: music, role: Role.admin, onSignOut: () async {}, dock: DockController(MemoryDockStore(), FakeInstalledApps([])), initialTab: 'icons')),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('2 apps tienen un icono elegido a mano.'), findsOneWidget);
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(icons.suggestAll, isTrue);
    await tester.tap(find.byKey(const Key('settings-icons-reset')));
    await tester.pumpAndSettle();
    expect(icons.chosen, isEmpty);
    expect(find.text('No has elegido ninguno.'), findsOneWidget);
  });
}
