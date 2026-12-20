import 'dart:async';

import 'package:kyora_mobile/KYORA/data/tv/lg_webos_driver.dart';
import 'package:kyora_mobile/KYORA/data/tv/screen_cast.dart';
import 'package:kyora_mobile/KYORA/data/tv/tv_device.dart';
import 'package:kyora_mobile/KYORA/data/tv/tv_discovery.dart';
import 'package:kyora_mobile/KYORA/data/tv/tv_driver.dart';
import 'package:kyora_mobile/KYORA/data/tv/wake_on_lan.dart';

/// Una tele LG de mentira para las pruebas del mando y de la cuadrícula.
const lgTv = TvDevice(id: 'lg:sala', name: 'LG de la sala', host: '192.168.1.50');

/// Un controlador falso: apunta lo que le mandan y deja a la prueba decidir cómo está la conexión.
class FakeTvDriver implements TvDriver {
  FakeTvDriver({this.link = TvLink.online, this.mac, this.clientKey, this.volume = 20});

  /// Cómo queda tras `connect()`.
  TvLink link;
  final String? mac, clientKey;
  int volume;

  final calls = <String>[];
  final _stream = StreamController<TvSnapshot>.broadcast();
  TvSnapshot _snap = const TvSnapshot();
  bool closed = false;

  List<TvApp> appList = const [
    TvApp(id: 'netflix', name: 'Netflix'),
    TvApp(id: 'youtube.leanback.v4', name: 'YouTube'),
    TvApp(id: 'spotify-beehive', name: 'Spotify'),
  ];
  /// Si no es nulo, `apps()` falla con esto (p. ej. «401 insufficient permissions»).
  TvException? appsError;
  int appsAsked = 0;
  List<TvChannel> channelList = const [TvChannel(id: 'c1', number: '1', name: 'Canal Uno'), TvChannel(id: 'c2', number: '2', name: 'Canal Dos')];
  List<TvInput> inputList = const [TvInput(id: 'HDMI_1', label: 'HDMI 1'), TvInput(id: 'HDMI_2', label: 'HDMI 2')];

  @override
  Stream<TvSnapshot> get snapshots => _stream.stream;

  @override
  TvSnapshot get snapshot => _snap;

  /// Cambia el estado desde la prueba (la tele «dice» algo).
  void emit(TvSnapshot next) {
    _snap = next;
    _stream.add(next);
  }

  @override
  Future<void> connect() async {
    calls.add('connect');
    _snap = TvSnapshot(
      link: link,
      volume: link == TvLink.online ? volume : null,
      mac: mac,
      clientKey: clientKey,
      detail: link == TvLink.offline ? 'La tele no contesta' : '',
    );
    _stream.add(_snap);
  }

  @override
  Future<void> close() async {
    closed = true;
    await _stream.close();
  }

  @override
  String? get screenShareAppId => 'com.webos.app.screenshare';

  @override
  Future<void> turnOff() async => calls.add('off');
  @override
  Future<void> volumeUp() async => calls.add('vol+');
  @override
  Future<void> volumeDown() async => calls.add('vol-');
  @override
  Future<void> setVolume(int value) async => calls.add('vol=$value');
  @override
  Future<void> mute(bool on) async => calls.add('mute=$on');
  @override
  Future<void> channelUp() async => calls.add('ch+');
  @override
  Future<void> channelDown() async => calls.add('ch-');
  @override
  Future<List<TvApp>> apps() async {
    appsAsked++;
    final error = appsError;
    if (error != null) throw error;
    return appList;
  }
  @override
  Future<void> launch(String appId) async => calls.add('launch:$appId');
  @override
  Future<List<TvChannel>> channels() async => channelList;
  @override
  Future<void> openChannel(String channelId) async => calls.add('channel:$channelId');
  @override
  Future<List<TvInput>> inputs() async => inputList;
  @override
  Future<void> switchInput(String inputId) async => calls.add('input:$inputId');
  @override
  Future<void> button(TvButton button) async => calls.add('btn:${button.name}');
  @override
  Future<void> media(TvMedia action) async => calls.add('media:${action.name}');
  @override
  Future<void> text(String text, {bool replace = false}) async => calls.add('text${replace ? '=' : ':'}$text');
  @override
  Future<void> enter() async => calls.add('enter');
  @override
  Future<void> openUrl(String url) async => calls.add('url:$url');
  @override
  Future<void> submitCode(String code) async => calls.add('code:$code');
}

/// Un buscador falso: suelta las teles que se le dieron.
class FakeTvDiscovery implements TvDiscovery {
  FakeTvDiscovery([this.found = const []]);

  List<TvDevice> found;
  int searches = 0;

  @override
  Stream<TvDevice> search({Duration timeout = const Duration(seconds: 5)}) async* {
    searches++;
    for (final tv in found) {
      yield tv;
    }
  }
}

/// Apunta a quién se le mandó el paquete de encendido.
class FakeWaker implements TvWaker {
  final woken = <String>[];
  bool ok = true;

  @override
  Future<bool> wake(String mac) async {
    woken.add(mac);
    return ok;
  }
}

/// El «Transmitir» y el espejo de mentira.
class FakeScreenCast implements ScreenCast {
  bool panelAvailable = true;

  /// Lo que contesta al empezar el espejo (`null`: el usuario no dio el permiso).
  String? url = 'http://192.168.1.2:47830/';
  int panels = 0, starts = 0, stops = 0;
  bool on = false;

  @override
  Future<bool> openCastPanel() async {
    panels++;
    return panelAvailable;
  }

  @override
  Future<String?> mirrorStart() async {
    starts++;
    if (url != null) on = true;
    return url;
  }

  @override
  Future<void> mirrorStop() async {
    stops++;
    on = false;
  }

  @override
  Future<bool> mirroring() async => on;
}
