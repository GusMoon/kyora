/// Todo lo que HERA tiene abierto mientras está en marcha: los datos que usa ([HeraServices], falsos en las pruebas) y sus controladores
/// ([HeraState]). Las pantallas lo leen con `HeraScope.of(context)`.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../KYORA/data/account_backend.dart';
import '../../KYORA/data/alarm_scheduler.dart';
import '../../KYORA/data/app_lock_store.dart';
import '../../KYORA/data/audio_engine.dart';
import '../../KYORA/data/background_playback.dart';
import '../../KYORA/data/duration_cache.dart';
import '../../KYORA/data/hera_chat.dart';
import '../../KYORA/data/installed_apps.dart';
import '../../KYORA/data/local_notifier.dart';
import '../../KYORA/data/location_sharing.dart';
import '../../KYORA/data/music_backend.dart';
import '../../KYORA/data/music_store.dart';
import '../../KYORA/data/system_info.dart';
import '../../KYORA/data/tv/tv_device.dart';
import '../../KYORA/data/tv/tv_discovery.dart';
import '../../KYORA/data/tv/tv_driver.dart';
import '../../KYORA/data/tv/wake_on_lan.dart';
import '../../KYORA/data/vault_source.dart';
import '../../KYORA/state/app_lock_controller.dart';
import '../../KYORA/state/claude_controller.dart' show ListenService;
import '../../KYORA/state/local_music_controller.dart';
import '../../KYORA/state/music_controller.dart';
import '../../KYORA/state/player_controller.dart';
import '../../KYORA/state/tv_controller.dart';
import '../../KYORA/state/tv_directory.dart';
import '../data/location.dart';
import '../data/phone_library.dart';
import '../data/store.dart';
import 'chat.dart';
import 'library.dart';
import 'location.dart';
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

  HeraTab tab = HeraTab.all;

  /// Con el PIN activado, los archivos quedan abiertos hasta salir de la app.
  bool filesUnlocked = false;

  TvController? _tv;
  bool _listening = false;
  bool _allowed = true;
  StreamSubscription<String>? _taps;
  bool _disposed = false;

  bool get signedIn => services.account.signedIn;

  Future<void> start() async {
    network.start();
    await network.poll();
    _allowed = network.serverAllowed;
    unawaited(lock.start());
    unawaited(library.refresh());
    unawaited(chat.start());
    unawaited(location.resume());
    _taps = services.notifier?.taps.where((p) => p == HeraChat.tapPayload).listen((_) => go(HeraTab.chat));
    await music.start(remote: signedIn && network.serverAllowed);
    if (_disposed) return;
    await local.refresh();
    _listen();
  }

  void go(HeraTab next) {
    if (tab == next) return;
    if (tab == HeraTab.tv) _tv?.detach();
    tab = next;
    if (next == HeraTab.tv) _tv?.attach();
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
    lock.cameBack();
  }

  void paused() {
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
    // antes de salir: después ya no hay sesión para avisar al servidor
    await location.disable();
    await services.account.signOut();
    await settings.signedOut();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_taps?.cancel());
    settings.removeListener(_settingsChanged);
    network.removeListener(_networkChanged);
    _tv?.detach();
    _tv?.dispose();
    player.dispose();
    local.dispose();
    music.dispose();
    lock.dispose();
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
