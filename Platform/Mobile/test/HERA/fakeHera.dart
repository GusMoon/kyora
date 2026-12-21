/// Los falsos de HERA para las pruebas: cuenta, chat, teléfono (archivos en memoria) y los servicios armados.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/hera/app.dart';
import 'package:kyora_mobile/hera/data/location.dart';
import 'package:kyora_mobile/hera/data/phoneLibrary.dart';
import 'package:kyora_mobile/hera/data/store.dart';
import 'package:kyora_mobile/hera/state/heraState.dart';
import 'package:kyora_mobile/kyora/data/accountBackend.dart';
import 'package:kyora_mobile/kyora/data/appLockStore.dart';
import 'package:kyora_mobile/kyora/data/chatBackend.dart';
import 'package:kyora_mobile/kyora/data/heraChat.dart';
import 'package:kyora_mobile/kyora/data/installedApps.dart';
import 'package:kyora_mobile/kyora/data/locationSharing.dart';
import 'package:kyora_mobile/kyora/data/phoneNotifications.dart';
import 'package:kyora_mobile/kyora/data/systemInfo.dart';
import 'package:kyora_mobile/kyora/data/tv/tvDevice.dart';
import 'package:kyora_mobile/kyora/data/vaultSource.dart';
import 'package:kyora_mobile/kyora/data/weatherStore.dart';
import 'package:kyora_mobile/kyora/models/profile.dart';
import 'package:kyora_mobile/kyora/state/tvDirectory.dart';

import '../fakeEngine.dart';
import '../fakeNotifier.dart';
import '../fakeTv.dart';
import '../music_test.dart' show FakeMusicBackend, FakeSaver, MemoryMusicStore;
import '../weather_test.dart' show FakeWeather;

class FakeHeraAccount implements AccountBackend {
  FakeHeraAccount({this.uid, this.verified = true});

  String? uid;
  bool verified;
  final claims = <String>[];
  ChatException? signInError;

  @override
  bool get signedIn => uid != null;
  @override
  String? get userId => uid;
  @override
  Stream<void> get authChanges => const Stream.empty();

  @override
  Future<void> signIn(String identifier, String password) async {
    if (signInError case final error?) throw error;
    uid = 'fam-1';
  }

  @override
  Future<void> claimAccount(String code) async {
    claims.add(code);
    verified = true;
  }

  @override
  Future<void> signOut() async => uid = null;

  @override
  Future<Profile?> myProfile() async => Profile(id: uid ?? 'fam-1', username: 'ana', role: Role.intern, verified: verified);
}

class FakeLocationDevice implements LocationDevice {
  /// Lo que contestará Android al pedir los permisos.
  bool willGrant = true;
  bool willGrantBackground = true;

  bool granted = false;
  bool background = false;
  String? token;
  final calls = <String>[];

  @override
  Future<LocationStatus> status() async => LocationStatus(granted: granted, background: background, configured: token != null);
  @override
  Future<bool> askPermission() async {
    calls.add('ask');
    return granted = willGrant;
  }

  @override
  Future<bool> askBackground() async {
    calls.add('background');
    return background = willGrantBackground;
  }

  @override
  Future<void> openSettings() async => calls.add('settings');
  @override
  Future<void> start(String token) async {
    calls.add('start');
    this.token = token;
  }

  @override
  Future<void> resume() async => calls.add('resume');
  @override
  Future<void> stop() async {
    calls.add('stop');
    token = null;
  }
}

class FakeLocationBackend implements LocationSharingBackend {
  int starts = 0;
  int stops = 0;
  ChatException? error;

  @override
  Future<String> startSharing() async {
    if (error case final e?) throw e;
    return 'clave-${++starts}';
  }

  @override
  Future<void> stopSharing() async {
    if (error case final e?) throw e;
    stops++;
  }
}

class FakeHeraChat implements HeraChatBackend {
  final messages = <HeraMessage>[];
  final uploads = <String, Uint8List>{};
  final _changes = StreamController<void>.broadcast();

  /// Si no es nulo, mandar falla con esto.
  ChatException? sendError;
  final readFor = <String>[];
  int _minute = 0;

  @override
  String? userId = 'fam-1';

  HeraMessage receive(String body, {String member = 'fam-1'}) {
    final message = HeraMessage(id: 'admin-${messages.length}', memberId: member, senderId: 'admin', createdAt: DateTime.utc(2026, 12, 20, 10, _minute++), body: body);
    messages.add(message);
    _changes.add(null);
    return message;
  }

  @override
  Future<List<HeraMessage>> list(String memberId, {int limit = 200}) async => [for (final m in messages) if (m.memberId == memberId) m];

  @override
  Future<HeraMessage> send({required String id, required String memberId, String body = '', HeraUpload? file}) async {
    if (sendError case final error?) throw error;
    final message = HeraMessage(
      id: id,
      memberId: memberId,
      senderId: userId!,
      createdAt: DateTime.utc(2026, 12, 20, 10, _minute++),
      body: body,
      filePath: file == null ? null : '$memberId/$id/${file.name}',
      fileName: file?.name,
      mime: file?.mime,
      sizeBytes: file?.bytes.length ?? 0,
    );
    if (file != null) uploads[message.filePath!] = file.bytes;
    messages.add(message);
    return message;
  }

  @override
  Future<void> markRead(String memberId) async => readFor.add(memberId);

  @override
  Future<Uint8List> download(String path) async => uploads[path] ?? Uint8List.fromList([1]);

  @override
  Future<void> delete(HeraMessage message) async => messages.removeWhere((m) => m.id == message.id);

  @override
  Future<List<HeraThread>> threads() async => [HeraThread(memberId: 'fam-1', username: 'ana', last: messages.lastOrNull, unread: 0)];

  @override
  Stream<void> changes() => _changes.stream;
}

PhoneFile phoneFile(String path, FileKind kind, {int size = 2048}) =>
    PhoneFile(path: path, name: path.split('/').last, size: size, modified: DateTime(2026, 12, 19, 9), kind: kind);

/// Un HERA de mentira entero.
class HeraHarness {
  HeraHarness({bool signedIn = true, PhoneIndex? phone, bool wifi = true, bool locationAsked = true}) {
    account = FakeHeraAccount(uid: signedIn ? 'fam-1' : null);
    if (signedIn) {
      store.values['userId'] = 'fam-1';
      store.values['username'] = 'ana';
      // ya contestó la pregunta de la ubicación (la prueban aparte)
      if (locationAsked) store.values['locationAsked'] = 'true';
    }
    index =
        phone ??
        PhoneIndex(
          images: [phoneFile('/phone/DCIM/playa.jpg', FileKind.image), phoneFile('/phone/Pictures/gato.png', FileKind.image)],
          files: [phoneFile('/phone/Download/factura.pdf', FileKind.pdf), phoneFile('/phone/Documents/carta.docx', FileKind.document), phoneFile('/phone/Download/fotos.zip', FileKind.archive)],
        );
    vault.allFiles = true;
    vault.storage = const [VaultFolder(uri: '/phone', name: 'Teléfono')];
    system = FakeSystemInfo(SystemStats(storageTotal: 128000000000, storageFree: 64000000000, transport: wifi ? 'wifi' : 'none', ip: wifi ? '192.168.1.7' : null, wifi: true));
  }

  late final FakeHeraAccount account;
  late final FakeSystemInfo system;
  late final PhoneIndex index;
  final chat = FakeHeraChat();
  final locationDevice = FakeLocationDevice();
  final locationBackend = FakeLocationBackend();
  final music = FakeMusicBackend();
  final musicStore = MemoryMusicStore();
  final saver = FakeSaver();
  final engine = FakeEngine();
  final store = MemoryHeraStore();
  final vault = FakeVaultSource();
  final apps = FakeInstalledApps([InstalledApp(package: 'com.example.radio', label: 'Radio', icon: Uint8List(0))]);
  final discovery = FakeTvDiscovery([lgTv, const TvDevice(id: 'androidtv:tcl', name: 'TCL del cuarto', host: '192.168.1.60', brand: 'androidtv')]);
  final tvDrivers = <String, FakeTvDriver>{};
  final notifier = FakeNotifier();
  final phoneNotes = FakePhoneNotifications();
  final weather = FakeWeather();
  final weatherStore = MemoryWeatherStore();

  /// Las teles que contestan si se les pregunta en su dirección.
  final reachableTvs = <String, TvDevice>{};
  late final tvs = TvDirectory(discovery: discovery);

  HeraServices get services => HeraServices(
    account: account,
    chat: chat,
    music: music,
    musicStore: musicStore,
    saver: saver,
    engine: () => engine,
    store: store,
    vault: vault,
    system: system,
    apps: apps,
    tvDirectory: tvs,
    lockStore: MemoryAppLockStore(),
    notifier: notifier,
    tvDriverFactory: (device) => tvDrivers[device.id] = FakeTvDriver(),
    tvWaker: FakeWaker(),
    locationDevice: locationDevice,
    locationBackend: locationBackend,
    phone: phoneNotes,
    weather: weather,
    weatherStore: weatherStore,
    scan: (roots) async => index,
    tvProbe: (host) async => reachableTvs[host],
    mediaScan: (paths) async {},
  );

  /// Abre HERA en un teléfono en vertical.
  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(HeraApp(services: services));
    await settle(tester);
  }
}

/// Varios fotogramas: HERA mira la red cada pocos segundos, así que `pumpAndSettle` no terminaría.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}

/// Acerca algo que quedó fuera de la vista. `ensureVisible` corre además las páginas de las secciones: se dejan donde estaban.
Future<void> reveal(WidgetTester tester, Finder finder) async {
  if (finder.hitTestable().evaluate().isNotEmpty) return;
  final pages = find.byKey(const Key('hera-pages'));
  final controller = pages.evaluate().isEmpty ? null : tester.widget<PageView>(pages).controller;
  final page = controller?.page?.round();
  await tester.ensureVisible(finder);
  if (page != null) controller!.jumpToPage(page);
  await settle(tester);
}

/// Deja HERA apagado al final de la prueba para que no queden relojes en marcha.
Future<void> close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}
