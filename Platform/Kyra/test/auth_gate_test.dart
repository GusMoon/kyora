import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_chat/data/account_backend.dart';
import 'package:kyora_chat/data/chat_backend.dart';
import 'package:kyora_chat/data/dock_store.dart';
import 'package:kyora_chat/data/installed_apps.dart';
import 'package:kyora_chat/data/system_info.dart';
import 'package:kyora_chat/data/weather_store.dart';
import 'package:kyora_chat/models/profile.dart';
import 'package:kyora_chat/state/dock_controller.dart';
import 'package:kyora_chat/state/system_controller.dart';
import 'package:kyora_chat/state/weather_controller.dart';
import 'package:kyora_chat/theme.dart';
import 'package:kyora_chat/ui/auth_gate.dart';
import 'package:kyora_chat/ui/login_page.dart';
import 'package:kyora_chat/ui/section_host.dart';

import 'fake_backend.dart';
import 'sections.dart';
import 'fake_engine.dart';
import 'music_test.dart' show FakeMusicBackend, FakeSaver, MemoryMusicStore;
import 'weather_test.dart' show FakeWeather;

class FakeAccount implements AccountBackend {
  FakeAccount({String? uid, this.profile}) {
    _uid = uid;
  }

  String? _uid;
  Profile? profile;
  ChatException? profileError;
  ChatException? signInError;
  ChatException? claimError;
  int profileCalls = 0;

  /// Lo que se escribió para entrar (nombre o correo, contraseña) y los códigos que se canjearon.
  final List<(String, String)> signIns = [];
  final List<String> claims = [];
  final _changes = StreamController<void>.broadcast();

  @override
  bool get signedIn => _uid != null;

  @override
  String? get userId => _uid;

  @override
  Stream<void> get authChanges => _changes.stream;

  @override
  Future<void> signIn(String identifier, String password) async {
    final error = signInError;
    if (error != null) throw error;
    signIns.add((identifier, password));
    _uid = profile?.id ?? 'user-1';
    _changes.add(null);
  }

  @override
  Future<void> claimAccount(String code) async {
    final error = claimError;
    if (error != null) throw error;
    claims.add(code);
    final p = profile;
    if (p != null) profile = Profile(id: p.id, username: p.username, role: p.role, verified: true);
  }

  @override
  Future<void> signOut() async {
    _uid = null;
    _changes.add(null);
  }

  /// La sesión caduca sola (Supabase no pudo renovar el token): no es que la persona cierre sesión.
  void expire() {
    _uid = null;
    _changes.add(null);
  }

  /// La persona `uid` vuelve a tener sesión (entró otra vez).
  void restore(String uid) {
    _uid = uid;
    _changes.add(null);
  }

  @override
  Future<Profile?> myProfile() async {
    profileCalls++;
    final error = profileError;
    if (error != null) throw error;
    return profile;
  }
}

class MemoryRoleCache implements RoleCache {
  final Map<String, Role> roles = {};

  /// La última cuenta que entró (como la guarda el teléfono).
  String? last;

  @override
  Future<Role?> read(String userId) async => roles[userId];

  @override
  Future<void> write(String userId, Role role) async {
    roles[userId] = role;
    last = userId;
  }

  @override
  Future<({String userId, Role role})?> readLast() async {
    final id = last;
    final role = id == null ? null : roles[id];
    return id == null || role == null ? null : (userId: id, role: role);
  }
}

/// Cierra Configuración con la X: si hay una ficha abierta, la primera vez cierra la ficha y la segunda, la página.
Future<void> closeSettings(WidgetTester tester) async {
  for (var i = 0; i < 2 && find.byKey(const Key('settings-close')).evaluate().isNotEmpty; i++) {
    await tester.tap(find.byKey(const Key('settings-close')));
    await tester.pumpAndSettle();
  }
}

Future<void> settle(WidgetTester tester, [int ms = 60]) async {
  await tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
  await tester.pump();
}

void main() {
  late FakeBackend chat;
  late FakeMusicBackend music;
  late MemoryRoleCache cache;

  setUp(() {
    chat = FakeBackend();
    music = FakeMusicBackend();
    cache = MemoryRoleCache();
  });

  Future<void> openGate(WidgetTester tester, FakeAccount account, {DockController? dock, WeatherController? weather, SystemController? system}) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: AuthGate(
        account: account,
        chat: chat,
        music: music,
        musicStore: MemoryMusicStore(since: DateTime.utc(2026, 10, 1)),
        saver: FakeSaver(),
        roleCache: cache,
        engine: FakeEngine.new,
        dock: dock,
        weather: weather,
        system: system,
      ),
    ));
    await settle(tester);
  }

  const admin = Profile(id: 'user-1', username: 'gustavo', role: Role.admin);
  const ana = Profile(id: 'user-1', username: 'ana', role: Role.intern);

  Future<void> signOutFromSettings(WidgetTester tester) async {
    await goToSection(tester, 'settings');
    await tester.pumpAndSettle();
    await revealSignOut(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings-sign-out')));
    await settle(tester);
    await tester.pumpAndSettle();
  }

  group('solo cuentas de administrador', () {
    Future<void> signInWith(WidgetTester tester, String email) async {
      await tester.enterText(find.byKey(const Key('email')), email);
      await tester.enterText(find.byKey(const Key('password')), 'secreta1');
      await tester.tap(find.byKey(const Key('login-button')));
      await settle(tester);
      await tester.pumpAndSettle();
    }

    testWidgets('sin sesión pide el acceso y no abre nada de la app', (tester) async {
      await openGate(tester, FakeAccount());
      expect(find.byKey(const ValueKey('admin-login')), findsOneWidget);
      expect(find.byType(SectionHost), findsNothing);
      expect(chat.calls, isEmpty);
      expect(music.listCalls, 0);
    });

    testWidgets('la última cuenta era administradora pero sin sesión: también pide el acceso', (tester) async {
      cache
        ..roles['user-1'] = Role.admin
        ..last = 'user-1';
      await openGate(tester, FakeAccount());
      expect(find.byKey(const ValueKey('admin-login')), findsOneWidget);
    });

    testWidgets('un administrador entra y tiene toda la app', (tester) async {
      final account = FakeAccount(profile: admin);
      await openGate(tester, account);
      await signInWith(tester, 'yo@correo.com');
      expect(account.signedIn, isTrue);
      expect(find.byKey(const Key('home-time')), findsOneWidget);
      expect(await menuOptions(tester), containsAll(['home', 'music', 'settings']));
      expect(await settingsTiles(tester), contains('nube')); // la Nube vive en Configuración
      expect(cache.roles['user-1'], Role.admin);
    });

    testWidgets('una cuenta que no es de administrador NO entra: se cierra su sesión y se dice por qué', (tester) async {
      final account = FakeAccount(profile: ana);
      await openGate(tester, account);
      await signInWith(tester, 'ana');
      expect(account.signedIn, isFalse);
      expect(find.byKey(const ValueKey('admin-login')), findsOneWidget);
      expect(find.byKey(const Key('home-time')), findsNothing);
      expect(find.byKey(const Key('login-notice')), findsOneWidget);
      expect(find.textContaining('solo para cuentas de administrador'), findsOneWidget);
      expect(chat.calls, isEmpty);
    });

    testWidgets('una cuenta sin perfil tampoco pasa', (tester) async {
      final account = FakeAccount(uid: 'user-3');
      await openGate(tester, account);
      await tester.pumpAndSettle();
      expect(account.signedIn, isFalse);
      expect(find.byKey(const ValueKey('admin-login')), findsOneWidget);
    });

    testWidgets('un administrador sin verificar no pasa', (tester) async {
      final account = FakeAccount(uid: 'user-1', profile: const Profile(id: 'user-1', username: 'gustavo', role: Role.admin, verified: false));
      await openGate(tester, account);
      await tester.pumpAndSettle();
      expect(account.signedIn, isFalse);
      expect(find.textContaining('no está verificada'), findsOneWidget);
    });
  });

  group('puerta por rol', () {
    testWidgets('si la sesión del administrador caduca sola nada se cierra: sigue en Inicio y Configuración lo avisa', (tester) async {
      final account = FakeAccount(uid: 'user-1', profile: admin);
      await openGate(tester, account);
      expect(find.byKey(const Key('home-time')), findsOneWidget);
      account.expire();
      await settle(tester);
      await tester.pumpAndSettle();
      expect(find.byType(LoginPage), findsNothing);
      expect(find.byKey(const Key('home-time')), findsOneWidget);
      await goToSection(tester, 'settings');
      await tester.pumpAndSettle();
      expect(find.text('SESIÓN CADUCADA'), findsOneWidget);
    });

    testWidgets('el menú ofrece Inicio, Música y Configuración; nada de lo retirado', (tester) async {
      await openGate(tester, FakeAccount(uid: 'user-1', profile: admin));
      final options = await menuOptions(tester);
      expect(options, containsAll(['home', 'music', 'settings']));
      for (final id in ['nube', 'clock', 'chats', 'contacts', 'finance']) {
        expect(options, isNot(contains(id)), reason: id);
      }
      final tiles = await settingsTiles(tester);
      expect(tiles, isNot(contains('voice')));
      expect(tiles, isNot(contains('improvements')));
    });

    testWidgets('el chat con la PC está en la Nube, dentro de Configuración', (tester) async {
      await openGate(tester, FakeAccount(uid: 'user-1', profile: admin));
      expect(find.byKey(const Key('chat-terminal')), findsNothing);
      await openFromSettings(tester, 'nube');
      expect(find.byKey(const Key('chat-terminal')), findsOneWidget); // sin Vault ni Supabase de archivos, es la única pestaña
      expect(chat.calls, contains('ensure'));
    });

    testWidgets('sin internet usa el rol de la última vez', (tester) async {
      cache.roles['user-1'] = Role.admin;
      final account = FakeAccount(uid: 'user-1')..profileError = const ChatException('Sin conexión con Supabase', retryable: true, code: 'offline');
      await openGate(tester, account);
      expect(await settingsTiles(tester), contains('nube'));
    });

    testWidgets('sin internet y sin rol guardado lo dice y deja reintentar', (tester) async {
      final account = FakeAccount(uid: 'user-1')..profileError = const ChatException('Sin conexión con Supabase', retryable: true, code: 'offline');
      await openGate(tester, account);
      expect(find.byKey(const Key('role-error')), findsOneWidget);
      expect(find.text('Sin conexión con Supabase'), findsOneWidget);
      account
        ..profileError = null
        ..profile = admin;
      await tester.tap(find.byKey(const Key('role-retry')));
      await tester.pump();
      await settle(tester);
      await tester.pump();
      expect(find.byKey(const Key('role-error')), findsNothing);
      expect(await settingsTiles(tester), contains('nube'));
    });

    testWidgets('el rol guardado de otra cuenta no se usa', (tester) async {
      cache.roles['otro'] = Role.admin;
      final account = FakeAccount(uid: 'user-2')..profileError = const ChatException('Sin conexión con Supabase', retryable: true, code: 'offline');
      await openGate(tester, account);
      expect(find.byKey(const Key('role-error')), findsOneWidget);
    });

    testWidgets('al cerrar sesión vuelve al acceso', (tester) async {
      await openGate(tester, FakeAccount(uid: 'user-1', profile: admin));
      expect(find.byKey(const Key('home-time')), findsOneWidget);
      await signOutFromSettings(tester);
      expect(find.byKey(const ValueKey('admin-login')), findsOneWidget);
    });
  });

  group('Kyra solo es launcher con el administrador dentro', () {
    late FakeInstalledApps apps;
    late DockController dock;

    setUp(() {
      apps = FakeInstalledApps(const []);
      dock = DockController(MemoryDockStore(), apps);
    });

    testWidgets('sin sesión el launcher queda apagado', (tester) async {
      await openGate(tester, FakeAccount(), dock: dock);
      expect(apps.launcherEnabledCalls, [false]);
      expect(apps.launcherEnabled, isFalse);
    });

    testWidgets('el administrador lo enciende', (tester) async {
      await openGate(tester, FakeAccount(uid: 'user-1', profile: admin), dock: dock);
      expect(apps.launcherEnabledCalls, [true]);
      expect(apps.launcherEnabled, isTrue);
    });

    testWidgets('al cerrar sesión se apaga (y Kyra deja de ser la pantalla de inicio)', (tester) async {
      apps.launcher = true;
      await openGate(tester, FakeAccount(uid: 'user-1', profile: admin), dock: dock);
      expect(apps.launcherEnabledCalls, [true]);
      await signOutFromSettings(tester);
      expect(apps.launcherEnabledCalls, [true, false]);
      expect(dock.isLauncher, isFalse);
    });
  });

  group('el mosaico de funciones', () {
    tearDown(() => useCyberStyle(false));

    testWidgets('Inicio conserva el clima y el Bluetooth; el mosaico no trae sus atajos ni lo retirado', (tester) async {
      useCyberStyle(true);
      final weather = WeatherController(FakeWeather(), MemoryWeatherStore());
      final system = SystemController(FakeSystemInfo(const SystemStats(battery: 80, wifi: true, bluetooth: false, mobileData: true)), every: const Duration(hours: 1));
      addTearDown(weather.dispose);
      addTearDown(system.dispose);
      await openGate(tester, FakeAccount(uid: 'user-1', profile: admin), weather: weather, system: system, dock: DockController(MemoryDockStore(), FakeInstalledApps([])));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('home-weather')), findsOneWidget);
      expect(find.byKey(const Key('quick-bluetooth')), findsOneWidget);
      await pinch(tester);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('function-mosaic')), findsOneWidget);
      expect(find.byKey(const Key('mosaic-home')), findsOneWidget);
      expect(find.byKey(const Key('mosaic-settings')), findsOneWidget);
      for (final id in ['clock', 'voice-command', 'cfg-voice', 'quick-bluetooth', 'cfg-weather', 'cfg-dock']) {
        expect(find.byKey(Key('mosaic-$id')), findsNothing, reason: id);
      }
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await goToSection(tester, 'settings');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('mosaic-tile-weather')), findsOneWidget); // la ficha «Clima» sigue en Configuración
    });
  });
}
