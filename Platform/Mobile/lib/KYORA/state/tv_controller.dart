/// El mando de una televisión: guarda lo que ella dice (volumen, app de delante, apps, canales) y manda las órdenes.
///
/// Se conecta al abrir su pantalla ([attach]) y se suelta al salir ([detach]). Si se corta, vuelve a probar con esperas crecientes (la
/// tele puede estar apagándose o encendiéndose). Encenderla es otra cosa: una tele apagada no tiene conexión, así que se le manda
/// Wake-on-LAN con la MAC que aprendió la primera vez.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/tv/lg_webos_driver.dart';
import '../data/tv/tv_device.dart';
import '../data/tv/tv_driver.dart';
import '../data/tv/wake_on_lan.dart';

/// Qué mueve el dial de la tele.
enum TvDial { volume, channel }

class TvController extends ChangeNotifier {
  TvController(
    TvDevice device, {
    TvDriverFactory? driverFactory,
    TvWaker? waker,
    this.onDevice,
    this.retryDelays = const [Duration(seconds: 2), Duration(seconds: 4), Duration(seconds: 8), Duration(seconds: 15)],
  }) : _device = device,
       _factory = driverFactory ?? tvDriverFor,
       _waker = waker ?? const UdpWaker();

  final TvDriverFactory _factory;
  final TvWaker _waker;

  /// Avisa cuando la tele cambió algo que hay que recordar (clave, MAC, favoritas).
  final void Function(TvDevice device)? onDevice;
  final List<Duration> retryDelays;

  TvDevice _device;
  TvDriver? _driver;
  StreamSubscription<TvSnapshot>? _sub;
  Timer? _retry;
  int _attempt = 0;
  bool _attached = false;
  bool _disposed = false;
  DateTime? _wakingUntil;

  TvDevice get device => _device;
  TvSnapshot snapshot = const TvSnapshot();

  /// Lo último que hay que decirle al usuario (un fallo, una indicación).
  String note = '';

  List<TvApp> apps = const [];
  bool appsLoaded = false;
  List<TvChannel> channels = const [];
  bool channelsLoaded = false;
  List<TvInput> inputs = const [];
  TvDial dial = TvDial.volume;

  bool get online => snapshot.link == TvLink.online;
  bool get waking => _wakingUntil != null && DateTime.now().isBefore(_wakingUntil!);

  /// Las apps, con las favoritas primero.
  List<TvApp> get orderedApps {
    final fav = _device.favorites;
    final first = [for (final id in fav) ...apps.where((a) => a.id == id)];
    return [...first, ...apps.where((a) => !fav.contains(a.id))];
  }

  bool isFavorite(String appId) => _device.favorites.contains(appId);

  String? get screenShareAppId => _driver?.screenShareAppId;

  // ── conexión ────────────────────────────────────────────────────────────────

  void attach() {
    if (_attached) return;
    _attached = true;
    _attempt = 0;
    unawaited(_connect());
  }

  void detach() {
    _attached = false;
    _retry?.cancel();
    unawaited(_release());
  }

  Future<void> _release() async {
    final sub = _sub;
    final driver = _driver;
    _sub = null;
    _driver = null;
    unawaited(sub?.cancel());
    await driver?.close();
    apps = const [];
    appsLoaded = false;
    channels = const [];
    channelsLoaded = false;
    snapshot = const TvSnapshot();
  }

  Future<void> _connect() async {
    if (!_attached || _disposed) return;
    await _release();
    final driver = _driver = _factory(_device);
    _sub = driver.snapshots.listen(_onSnapshot);
    snapshot = const TvSnapshot(link: TvLink.connecting);
    _notify();
    await driver.connect();
    if (!_attached || _disposed || _driver != driver) return;
    _onSnapshot(driver.snapshot);
    if (!online && _mayRetry(snapshot.link)) _scheduleRetry();
  }

  /// Con un código en la pantalla no se reconecta solo: cada intento pondría otro código distinto.
  bool _mayRetry(TvLink link) => link != TvLink.code && !(link == TvLink.refused && !features.wakeOnLan);

  TvFeatures get features => tvFeaturesFor(_device.brand);

  /// El código que enseña la tele (Google TV), para terminar de emparejar.
  Future<void> submitCode(String code) async {
    final driver = _driver;
    if (driver == null) return;
    note = '';
    try {
      await driver.submitCode(code);
    } on TvException catch (e) {
      note = e.message;
    }
    _notify();
  }

  void _onSnapshot(TvSnapshot next) {
    final was = snapshot.link;
    snapshot = next;
    if (next.detail.isNotEmpty) note = next.detail;
    if (next.link == TvLink.online) {
      _attempt = 0;
      _wakingUntil = null;
      if (was != TvLink.online) note = '';
      _remember(next);
      if (!appsLoaded) unawaited(loadApps());
    } else if (was == TvLink.online && next.link == TvLink.offline && _attached) {
      _scheduleRetry();
    }
    _notify();
  }

  void _remember(TvSnapshot s) {
    final key = s.clientKey, mac = s.mac;
    final changed = (key != null && key.isNotEmpty && key != _device.clientKey) || (mac != null && mac != _device.mac);
    if (!changed) return;
    _device = _device.copyWith(clientKey: key, mac: mac);
    onDevice?.call(_device);
  }

  void _scheduleRetry() {
    _retry?.cancel();
    if (!_attached || _disposed) return;
    final wait = retryDelays[_attempt.clamp(0, retryDelays.length - 1)];
    _attempt++;
    _retry = Timer(wait, () => unawaited(_connect()));
  }

  /// Vuelve a probar ya (el botón «Reintentar»).
  void reconnect() {
    _attempt = 0;
    _retry?.cancel();
    unawaited(_connect());
  }

  // ── encender y apagar ───────────────────────────────────────────────────────

  Future<void> togglePower() => online ? powerOff() : powerOn();

  Future<void> powerOff() => _run(() => _driver!.turnOff());

  /// Enciende la tele con Wake-on-LAN y se queda probando a conectar durante un rato.
  Future<void> powerOn() async {
    final mac = _device.mac;
    if (!features.wakeOnLan) {
      note = 'La tele no contesta. Enciéndela con su mando y activa en sus ajustes el «Arranque rápido» (o la red en reposo) para encenderla desde aquí.';
      _notify();
      reconnect();
      return;
    }
    if (mac == null) {
      note = 'Aún no sé cómo encender esta tele. Enciéndela una vez con su mando y conecta desde aquí: así aprendo su dirección.';
      _notify();
      return;
    }
    var sent = false;
    for (var i = 0; i < 3; i++) {
      sent = await _waker.wake(mac) || sent;
      if (i < 2) await Future<void>.delayed(const Duration(milliseconds: 400));
    }
    if (!sent) {
      note = 'No se pudo mandar la orden de encendido por la Wi-Fi.';
      _notify();
      return;
    }
    _wakingUntil = DateTime.now().add(const Duration(seconds: 45));
    note = 'Encendiendo… (si no enciende, activa «Encender por Wi-Fi» en los ajustes de la tele)';
    _attempt = 0;
    _notify();
    _scheduleRetry();
  }

  // ── lo del mando ────────────────────────────────────────────────────────────

  Future<void> volumeUp() => _run(() => _driver!.volumeUp());
  Future<void> volumeDown() => _run(() => _driver!.volumeDown());
  Future<void> toggleMute() => _run(() => _driver!.mute(!snapshot.muted));
  Future<void> channelUp() => _run(() => _driver!.channelUp());
  Future<void> channelDown() => _run(() => _driver!.channelDown());
  Future<void> button(TvButton b) => _run(() => _driver!.button(b));
  Future<void> media(TvMedia m) => _run(() => _driver!.media(m));
  Future<void> launch(String appId) => _run(() => _driver!.launch(appId));
  Future<void> openChannel(String id) => _run(() => _driver!.openChannel(id));
  Future<void> switchInput(String id) => _run(() => _driver!.switchInput(id));
  Future<void> text(String value, {bool replace = false}) => _run(() => _driver!.text(value, replace: replace));
  Future<void> enter() => _run(() => _driver!.enter());
  Future<void> openUrl(String url) => _run(() => _driver!.openUrl(url));

  /// Quita el aviso de la pantalla.
  void dismissNote() {
    if (note.isEmpty) return;
    note = '';
    _notify();
  }

  void cycleDial() {
    dial = dial == TvDial.volume ? TvDial.channel : TvDial.volume;
    _notify();
  }

  /// Un giro del dial: hacia delante sube (volumen o canal), hacia atrás baja.
  void turnDial(int steps) {
    if (steps == 0 || !online) return;
    for (var i = 0; i < steps.abs(); i++) {
      if (dial == TvDial.volume) {
        unawaited(steps > 0 ? volumeUp() : volumeDown());
      } else {
        unawaited(steps > 0 ? channelUp() : channelDown());
      }
    }
  }

  Future<void> loadApps() async {
    final driver = _driver;
    if (driver == null || !online) return;
    try {
      apps = await driver.apps();
      appsLoaded = true;
    } on TvException catch (e) {
      // sin lista no se queda en blanco: salen las apps de siempre, que se pueden abrir igual
      apps = commonTvApps(_device.brand);
      appsLoaded = true;
      if (e.denied && !_repaired) {
        _repaired = true;
        await _repair();
        return;
      }
      note = e.message;
    }
    _notify();
  }

  bool _repaired = false;

  /// La tele guardó el emparejamiento con menos permisos: se olvida la clave y se empareja de nuevo (la tele vuelve a preguntar «¿Permitir?»).
  Future<void> _repair() async {
    _device = _device.withoutKey();
    onDevice?.call(_device);
    _attempt = 0;
    await _connect();
    note = 'A la tele le faltaban permisos: acepta «Permitir» otra vez en su pantalla.';
    _notify();
  }

  Future<void> loadChannels() async {
    final driver = _driver;
    if (driver == null || !online) return;
    try {
      channels = await driver.channels();
      channelsLoaded = true;
    } on TvException catch (e) {
      note = e.message;
    }
    _notify();
  }

  Future<void> loadInputs() async {
    final driver = _driver;
    if (driver == null || !online) return;
    try {
      inputs = await driver.inputs();
    } on TvException catch (e) {
      note = e.message;
    }
    _notify();
  }

  /// Cambia el nombre con que se ve (quien llama lo guarda en la lista de teles).
  void rename(String name) {
    _device = _device.copyWith(name: name);
    _notify();
  }

  void toggleFavorite(String appId) {
    final fav = [..._device.favorites];
    if (!fav.remove(appId)) fav.add(appId);
    _device = _device.copyWith(favorites: fav);
    onDevice?.call(_device);
    _notify();
  }

  /// Abre en la tele la app de «pantalla compartida», para que aparezca al transmitir desde el móvil.
  Future<void> openScreenShare() async {
    final id = screenShareAppId;
    if (id != null) await launch(id);
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_driver == null || !online) return;
    try {
      await action();
    } on TvException catch (e) {
      note = e.message;
      _notify();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _attached = false;
    _retry?.cancel();
    unawaited(_release());
    super.dispose();
  }
}
