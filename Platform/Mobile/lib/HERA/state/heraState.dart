/// Todo lo que HERA tiene abierto mientras está en marcha: los datos que usa ([HeraServices], falsos en las pruebas) y sus controladores
/// ([HeraState]). Las pantallas lo leen con `HeraScope.of(context)`.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../kyora/data/accountBackend.dart';
import '../../kyora/data/alarmScheduler.dart';
import '../../kyora/data/appLockStore.dart';
import '../../kyora/data/audioEngine.dart';
import '../../kyora/data/backgroundPlayback.dart';
import '../../kyora/data/durationCache.dart';
import '../../kyora/data/heraChat.dart';
import '../../kyora/data/installedApps.dart';
import '../../kyora/data/localNotifier.dart';
import '../../kyora/data/locationSharing.dart';
import '../../kyora/data/musicBackend.dart';
import '../../kyora/data/musicStore.dart';
import '../../kyora/data/phoneNotifications.dart';
import '../../kyora/data/systemInfo.dart';
import '../../kyora/data/tv/tvDevice.dart';
import '../../kyora/data/tv/tvDiscovery.dart';
import '../../kyora/data/tv/tvDriver.dart';
import '../../kyora/data/tv/wakeOnLan.dart';
import '../../kyora/data/vaultSource.dart';
import '../../kyora/data/weatherService.dart';
import '../../kyora/data/weatherStore.dart';
import '../../kyora/state/appLockController.dart';
import '../../kyora/state/claudeController.dart' show ListenService;
import '../../kyora/state/localMusicController.dart';
import '../../kyora/state/musicController.dart';
import '../../kyora/state/playerController.dart';
import '../../kyora/state/tvController.dart';
import '../../kyora/state/tvDirectory.dart';
import '../../kyora/state/weatherController.dart';
import '../data/location.dart';
import '../data/phoneLibrary.dart';
import '../data/store.dart';
import 'chat.dart';
import 'library.dart';
import 'location.dart';
import 'messages.dart';
import 'reminders.dart';
import 'settings.dart';

/// Con qué habla HERA. Lo real se arma en `main.dart`; las pruebas ponen falsos.
class HeraServices {
  const HeraServices({
    required this.account,
    required this.chat,
    required this.music,
    required this.musicStore,
    required this.saver,
    required this.engine,
    required this.store,
    required this.vault,
    required this.system,
    required this.apps,
    required this.tvDirectory,
    required this.lockStore,
    this.alarms,
    this.notifier,
    this.listen,
    this.background,
    this.durations,
    this.tvDriverFactory,
    this.tvWaker,
    this.locationDevice,
    this.locationBackend,
    this.phone,
    this.weather,
    this.weatherStore,
    this.tvProbe = probeTv,
    this.scan = scanPhone,
    this.mediaScan = androidMediaScan,
    this.downloadDir,
    this.cacheDir,
    this.now,
  });

  final AccountBackend account;
  final HeraChatBackend chat;
  final MusicBackend music;
  final MusicStore musicStore;
  final TrackSaver saver;
  final AudioEngine Function() engine;
  final HeraStore store;
  final VaultSource vault;
  final SystemInfo system;
  final InstalledApps apps;
  final TvDirectory tvDirectory;
  final AppLockStore lockStore;
  final AlarmScheduler? alarms;
  final LocalNotifier? notifier;
  final ListenService? listen;
  final PlaybackHooks? background;
  final DurationCache? durations;
  final TvDriverFactory? tvDriverFactory;
  final TvWaker? tvWaker;

  /// La ubicación compartida (sin ellos, HERA no la pregunta).
  final LocationDevice? locationDevice;
  final LocationSharingBackend? locationBackend;

  /// Las notificaciones del teléfono (sin ellas, el Inicio no enseña sus mensajes).
  final PhoneNotificationSource? phone;

  /// El clima (sin él no sale su tarjeta) y dónde se recuerda la ciudad.
  final WeatherBackend? weather;
  final WeatherStore? weatherStore;

  /// Averigua qué tele hay en una dirección escrita a mano.
  final Future<TvDevice?> Function(String host) tvProbe;
  final Future<PhoneIndex> Function(List<String> roots) scan;
  final MediaScan mediaScan;

  /// Dónde se guardan los archivos del chat que se abren, y la carpeta temporal (la «caché»).
  final Future<String> Function()? downloadDir;
  final Future<String> Function()? cacheDir;
  final DateTime Function()? now;
}

/// Las pestañas de arriba.
enum HeraTab {
  all('Todo'),
  chat('Chats'),
  music('Música MP3'),
  images('Imágenes'),
  files('Archivos'),
  tv('TV');

  const HeraTab(this.label);

  final String label;
}

class HeraState extends ChangeNotifier {
  HeraState(this.services) {
    settings = HeraSettings(services.store);
    network = HeraNetwork(services.system, settings);
    chat = HeraChat(
      backend: services.chat,
      store: services.store,
      settings: settings,
      network: network,
      notifier: services.notifier,
      downloadDir: services.downloadDir,
      now: services.now,
    );
    reminders = HeraReminders(services.store, alarms: services.alarms, now: services.now);
    location = HeraLocation(settings: settings, device: services.locationDevice, backend: services.locationBackend);
    library = HeraLibrary(services.vault, scan: services.scan, mediaScan: services.mediaScan);
    final durations = services.durations ?? MemoryDurationCache();
    music = MusicController(services.music, services.musicStore, services.saver, gate: network);
    local = LocalMusicController(music, services.saver, durations: durations);
    player = PlayerController(services.music, services.engine(), durations: durations, art: local, hooks: services.background, gate: network);
    lock = AppLockController(services.lockStore, now: services.now);
    messages = PhoneMessages(services.phone);
    final forecast = services.weather;
    weather = forecast == null ? null : WeatherController(forecast, services.weatherStore ?? MemoryWeatherStore(), gate: network);
    settings.addListener(_settingsChanged);
    network.addListener(_networkChanged);
  }

  final HeraServices services;
  late final HeraSettings settings;
  late final HeraNetwork network;
  late final HeraChat chat;
  late final HeraReminders reminders;
  late final HeraLibrary library;
  late final HeraLocation location;
  late final MusicController music;
  late final LocalMusicController local;
  late final PlayerController player;
  late final AppLockController lock;
  late final PhoneMessages messages;
  late final WeatherController? weather;

  HeraTab tab = HeraTab.all;

  /// Con el PIN activado, los archivos quedan abiertos hasta salir de la app.
  bool filesUnlocked = false;

  TvController? _tv;
  bool _listening = false;
  bool _allowed = true;
  StreamSubscription<String>? _taps;
  bool _disposed = false;

  bool get signedIn => services.account.signedIn;

  /// ¿Está usando HERA sin cuenta? Sirve lo que no necesita internet; el chat y lo del servidor esperan a que entre con su correo.
  bool get guest => settings.userId == null;

  bool _running = false;

  // ── la tele preferida ──

  /// ¿Contestó la preferida la última vez que se miró? (`null` = todavía no se sabe).
  bool? _favoriteOnline;
  Timer? _favoriteTimer;

  TvDevice? get favoriteTv {
    final id = settings.favoriteTv;
    return id == null ? null : services.tvDirectory.byId(id);
  }

  /// ¿Está conectada la preferida? Con su mando abierto se sabe al momento.
  bool? get favoriteConnected => (_tv != null && _tv!.device.id == settings.favoriteTv && _tv!.online) ? true : _favoriteOnline;

  /// La pone como preferida, o la quita si ya lo era.
  Future<void> toggleFavoriteTv(String id) async {
    _favoriteOnline = null;
    await settings.setFavoriteTv(settings.favoriteTv == id ? null : id);
    await checkFavoriteTv();
  }

  Future<void> forgetTv(String id) async {
    services.tvDirectory.forget(id);
    if (settings.favoriteTv == id) await settings.setFavoriteTv(null);
  }

  /// Mira si la preferida contesta en su dirección. Con [search] primero la busca (por si cambió de dirección).
  Future<void> checkFavoriteTv({bool search = false}) async {
    if (favoriteTv == null) return;
    if (search && network.wifi) await services.tvDirectory.search();
    final tv = favoriteTv;
    if (tv == null || _disposed) return;
    final there = network.wifi ? await services.tvProbe(tv.host) : null;
    if (_disposed || settings.favoriteTv != tv.id) return;
    final online = there != null && there.brand == tv.brand;
    if (online == _favoriteOnline) return;
    _favoriteOnline = online;
    notifyListeners();
  }

  /// Mientras HERA está a la vista, se vuelve a mirar cada poco.
  void _watchFavorite() {
    unawaited(checkFavoriteTv(search: true));
    _favoriteTimer ??= Timer.periodic(const Duration(seconds: 15), (_) => unawaited(checkFavoriteTv()));
  }

  Future<void> start() async {
    // ya en marcha (por ejemplo, sin cuenta) y ahora entró con la suya
    if (_running) {
      await accountEntered();
      return;
    }
    _running = true;
    network.start();
    await network.poll();
    _allowed = network.serverAllowed;
    unawaited(lock.start());
    unawaited(library.refresh());
    unawaited(chat.start());
    unawaited(location.resume());
    unawaited(messages.start());
    unawaited(weather?.refresh());
    _watchFavorite();
    _taps = services.notifier?.taps.where((p) => p == HeraChat.tapPayload).listen((_) => go(HeraTab.chat));
    await music.start(remote: signedIn && network.serverAllowed);
    if (_disposed) return;
    await local.refresh();
    _listen();
  }

  /// Entró con su correo: se activa lo que necesita la cuenta (chat, canciones del servidor, ubicación y avisos).
  Future<void> accountEntered() async {
    if (guest || _disposed) return;
    await chat.enter();
    unawaited(location.resume());
    _listen();
    if (network.serverAllowed) {
      await music.connect();
      await music.refresh();
    }
    if (!_disposed) notifyListeners();
  }

  void go(HeraTab next) {
    if (tab == next) return;
    if (tab == HeraTab.tv) _tv?.detach();
    tab = next;
    if (next == HeraTab.tv) _tv?.attach();
    if (next == HeraTab.tv || next == HeraTab.all) unawaited(checkFavoriteTv());
    notifyListeners();
  }

  /// La tele que se está manejando (`null` = ninguna elegida: se enseña la búsqueda).
  TvController? get tv => _tv;

  /// Abre el mando de esa tele (o, con `null`, vuelve a la lista).
  void openTv(String? id) {
    final device = id == null ? null : services.tvDirectory.byId(id);
    if (device?.id == _tv?.device.id) {
      _tv?.attach();
      notifyListeners();
      return;
    }
    final old = _tv;
    old?.detach();
    _tv = device == null
        ? null
        : (TvController(device, driverFactory: services.tvDriverFactory, waker: services.tvWaker, onDevice: services.tvDirectory.update)..attach());
    notifyListeners();
    // se suelta cuando las pantallas ya no lo escuchan
    if (old != null) WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  /// Volvió a la app: se pone al día.
  void resumed() {
    unawaited(network.poll());
    unawaited(library.refresh());
    unawaited(chat.refresh());
    unawaited(local.refresh());
    unawaited(location.resume());
    unawaited(messages.refresh());
    unawaited(weather?.refresh());
    _watchFavorite();
    lock.cameBack();
  }

  void paused() {
    _favoriteTimer?.cancel();
    _favoriteTimer = null;
    lock.wentAway();
    filesUnlocked = false;
  }

  void _settingsChanged() {
    _listen();
    notifyListeners();
  }

  void _networkChanged() {
    final allowed = network.serverAllowed;
    if (allowed == _allowed) return;
    _allowed = allowed;
    if (allowed) unawaited(weather?.refresh());
    if (!signedIn) return;
    if (allowed) {
      unawaited(location.resume());
      unawaited(music.connect().then((_) => music.refresh()));
    } else {
      unawaited(music.disconnect());
    }
  }

  /// Con los avisos encendidos, Android deja a HERA en marcha para que lleguen aunque no esté a la vista.
  void _listen() {
    final want = settings.chatAlerts && signedIn && !settings.offline;
    if (want == _listening) return;
    _listening = want;
    if (want) {
      unawaited(services.notifier?.ensurePermissions());
      unawaited(services.listen?.start());
    } else {
      unawaited(services.listen?.stop());
    }
  }

  /// Cerrar sesión: se para la música del servidor y se olvidan los mensajes guardados.
  Future<void> signOut() async {
    await services.listen?.stop();
    _listening = false;
    await player.stop();
    await chat.leave();
    await music.disconnect();
    // antes de salir: después ya no hay sesión para avisar al servidor
    await location.disable();
    await services.account.signOut();
    await settings.signedOut();
  }

  @override
  void dispose() {
    _disposed = true;
    _favoriteTimer?.cancel();
    unawaited(_taps?.cancel());
    settings.removeListener(_settingsChanged);
    network.removeListener(_networkChanged);
    _tv?.detach();
    _tv?.dispose();
    player.dispose();
    local.dispose();
    music.dispose();
    lock.dispose();
    messages.dispose();
    weather?.dispose();
    library.dispose();
    location.dispose();
    reminders.dispose();
    chat.dispose();
    network.dispose();
    settings.dispose();
    super.dispose();
  }
}

class HeraScope extends InheritedWidget {
  const HeraScope({super.key, required this.state, required super.child});

  final HeraState state;

  static HeraState of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<HeraScope>()!.state;

  @override
  bool updateShouldNotify(HeraScope old) => old.state != state;
}
