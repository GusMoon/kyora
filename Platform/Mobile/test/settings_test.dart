import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/models/profile.dart';
import 'package:kyora_mobile/KYORA/state/music_controller.dart';
import 'package:kyora_mobile/KYORA/theme.dart';
import 'package:kyora_mobile/KYORA/ui/widgets/cut_border.dart';
import 'package:kyora_mobile/KYORA/ui/auth_gate.dart';
import 'package:kyora_mobile/KYORA/ui/config/config_section.dart';

import 'auth_gate_test.dart' show FakeAccount, MemoryRoleCache;
import 'fake_backend.dart';
import 'fake_engine.dart';
import 'music_test.dart' show FakeMusicBackend, FakeSaver, MemoryMusicStore;
import 'sections.dart';

void main() {
  group('colores', () {
    test('son los del holograma: azul marino, tarjetas translúcidas, texto blanco azulado y el azul de acento', () {
      final c = KyoraColors.classic();
      expect(c.background, const Color(0xFF040A16));
      expect(c.surface, const Color(0xFF0A1830));
      expect(c.ink, const Color(0xFFE6F3FF));
      expect(c.accent, holoBlue);
      expect(c.mine, c.ink); // mis burbujas, claras
      expect(c.onMine, c.background);
      expect(HSLColor.fromColor(c.background).lightness, lessThan(0.1)); // oscuro
      expect(HSLColor.fromColor(c.ink).lightness, greaterThan(0.9)); // claro
    });

    test('el texto se lee de sobra sobre el fondo y sobre las tarjetas, y el de encima del acento sobre el acento', () {
      final c = KyoraColors.classic();
      expect(contrastRatio(c.ink, c.background), greaterThanOrEqualTo(7));
      expect(contrastRatio(c.ink, c.surface), greaterThanOrEqualTo(7));
      expect(contrastRatio(c.onAccent, c.accent), greaterThanOrEqualTo(4.5));
    });

    test('el tema es oscuro, de esquinas cortadas (nada redondo) y sin sombras, y lleva los colores', () {
      final colors = KyoraColors.classic();
      final theme = buildTheme(colors);
      expect(theme.brightness, Brightness.dark);
      expect(theme.colorScheme.primary, colors.accent);
      expect(theme.colorScheme.surface, colors.background);
      expect(theme.scaffoldBackgroundColor, Colors.transparent); // el fondo lo pinta la pantalla
      expect(theme.extension<KyoraColors>()!.ink, colors.ink);
      expect((theme.inputDecorationTheme.border! as OutlineInputBorder).borderRadius, BorderRadius.zero);
      expect(theme.dialogTheme.shape, isA<CutBorder>());
      expect(theme.bottomSheetTheme.shape, isA<CutBorder>());
      expect(theme.snackBarTheme.shape, isA<CutBorder>());
      expect(theme.dialogTheme.elevation, 0);
      expect(theme.snackBarTheme.elevation, 0);
    });

    test('al cambiar de paleta los colores se funden, y sin otro tema se queda igual', () {
      final a = KyoraColors.classic();
      final b = a.copyWith(ink: const Color(0xFF000000));
      expect(a.lerp(b, 0).ink, a.ink);
      expect(a.lerp(b, 1).ink, b.ink);
      expect(a.lerp(b, 0.5).ink, isNot(a.ink));
      expect(a.lerp(null, 0.5).ink, a.ink);
    });

    testWidgets('context.colors da los del tema', (tester) async {
      Color? seen;
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: Builder(builder: (context) {
          seen = context.colors.accent;
          return const SizedBox();
        }),
      ));
      expect(seen, KyoraColors.classic().accent);
    });
  });

  group('Config', () {
    late MusicController music;

    Future<void> open(WidgetTester tester, {Role role = Role.admin, String? username = 'gustavo', Future<void> Function()? signOut, String? tab}) async {
      useLandscape(tester);
      music = MusicController(FakeMusicBackend(), MemoryMusicStore(since: DateTime.utc(2026, 10, 1)), FakeSaver());
      addTearDown(music.dispose);
      await tester.runAsync(music.start);
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: Scaffold(body: ConfigSection(music: music, role: role, username: username, onSignOut: signOut ?? () async {}, initialTab: tab)),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('pestañas a la izquierda (sin fondo de pantalla ni gestos) y el panel de la elegida a la derecha', (tester) async {
      await open(tester);
      expect(await settingsTiles(tester), containsAll(['account', 'music']));
      expect(find.byKey(const Key('config-tab-wallpaper')), findsNothing);
      expect(find.byKey(const Key('config-tab-gestures')), findsNothing);
      expect(find.text('gustavo'), findsWidgets);
      expect(find.text('ADMIN'), findsOneWidget);
      final tab = tester.getRect(find.byKey(const Key('config-tab-account')));
      final panel = tester.getRect(find.byKey(const ValueKey('config-panel-account')));
      expect(tab.right, lessThan(panel.left));
    });

    testWidgets('Música: la carpeta de las canciones y «Reproducir al entrar»', (tester) async {
      await open(tester, tab: 'music');
      expect(find.byKey(const Key('settings-folder')), findsOneWidget);
      expect(find.text('Reproducir al entrar'), findsOneWidget);
      await tester.tap(find.byKey(const Key('settings-auto-shuffle')));
      await tester.pumpAndSettle();
      expect(music.settings.autoShuffle, isFalse);
      await tester.ensureVisible(find.byKey(const Key('settings-album-shuffle')));
      await tester.tap(find.byKey(const Key('settings-album-shuffle')));
      await tester.pumpAndSettle();
      expect(music.settings.albumShuffle, isFalse);
    });

    testWidgets('un visitante se ve como visitante y sin nombre dice «Tu cuenta»', (tester) async {
      await open(tester, role: Role.intern, username: null);
      expect(find.text('Tu cuenta'), findsOneWidget);
      expect(find.text('VISITANTE'), findsOneWidget);
    });

    testWidgets('cerrar sesión llama a salir', (tester) async {
      var out = 0;
      await open(tester, signOut: () async => out++);
      await revealSignOut(tester);
      await tester.tap(find.byKey(const Key('settings-sign-out')));
      await tester.pumpAndSettle();
      expect(out, 1);
    });
  });

  group('desde la app', () {
    late FakeBackend chat;
    late FakeMusicBackend musicBackend;

    Future<void> openGate(WidgetTester tester, FakeAccount account) async {
      tester.view.physicalSize = const Size(400, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      reduceMotion(tester);
      chat = FakeBackend();
      musicBackend = FakeMusicBackend();
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: AuthGate(
          account: account,
          chat: chat,
          music: musicBackend,
          musicStore: MemoryMusicStore(since: DateTime.utc(2026, 10, 1)),
          saver: FakeSaver(),
          roleCache: MemoryRoleCache(),
          engine: FakeEngine.new,
        ),
      ));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump();
    }

    testWidgets('el administrador llega a Config desde su ficha del inicio y ocupa la sección entera (entre las dos barras)', (tester) async {
      await openGate(tester, FakeAccount(uid: 'u1', profile: const Profile(id: 'u1', username: 'gustavo', role: Role.admin)));
      expect(find.byType(ConfigSection), findsNothing);
      await goToSection(tester, 'settings');
      expect(find.byType(ConfigSection), findsOneWidget);
      expect(tester.getRect(find.byKey(const Key('settings-page'))), const Rect.fromLTRB(0, 44, 400, 774));
      expect(find.text('gustavo'), findsWidgets);
      expect(find.text('ADMIN'), findsOneWidget);
      await openSettingsTile(tester, 'account');
      expect(find.text('Cerrar sesión'), findsOneWidget);
      expect(find.text('Administrador'), findsOneWidget);
    });

    testWidgets('el administrador llega a Config y, al cerrar sesión desde allí, vuelve al acceso', (tester) async {
      final account = FakeAccount(uid: 'u2', profile: const Profile(id: 'u2', username: 'ana', role: Role.admin));
      await openGate(tester, account);
      await goToSection(tester, 'settings');
      expect(find.text('ADMIN'), findsOneWidget);
      await revealSignOut(tester);
      await tester.tap(find.byKey(const Key('settings-sign-out')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pumpAndSettle();
      expect(account.signedIn, isFalse);
      expect(find.byType(ConfigSection), findsNothing);
      expect(find.byKey(const Key('login-button')), findsOneWidget); // sin sesión solo queda el acceso
      expect(find.byKey(const Key('card-music')), findsNothing);
    });
  });
}
