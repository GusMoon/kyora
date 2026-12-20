/// El «controlador» de una marca de televisión: lo único que cambia entre una LG, una Samsung o una Roku. Todo lo demás (el mando, la
/// cuadrícula, la presentación) habla solo con esta interfaz. Añadir una marca = una clase que la implemente y una línea en [tvDriverFor].
library;

import 'dart:async';

import 'androidtv_driver.dart';
import 'lg_webos_driver.dart';
import 'tv_device.dart';

abstract class TvDriver {
  /// Cada cambio de estado (conexión, volumen, app de delante…).
  Stream<TvSnapshot> get snapshots;

  TvSnapshot get snapshot;

  /// Abre la conexión. Termina cuando la tele aceptó (o no); el resultado queda en [snapshot].
  Future<void> connect();

  Future<void> close();

  /// El id de la app de «pantalla compartida» de la tele (la que hay que abrir para que aparezca al transmitir), o `null`.
  String? get screenShareAppId;

  Future<void> turnOff();
  Future<void> volumeUp();
  Future<void> volumeDown();
  Future<void> setVolume(int value);
  Future<void> mute(bool on);
  Future<void> channelUp();
  Future<void> channelDown();

  Future<List<TvApp>> apps();
  Future<void> launch(String appId);
  Future<List<TvChannel>> channels();
  Future<void> openChannel(String channelId);
  Future<List<TvInput>> inputs();
  Future<void> switchInput(String inputId);

  Future<void> button(TvButton button);
  Future<void> media(TvMedia action);

  /// Escribe en la caja de texto que tenga la tele delante (con [replace], cambia todo lo que había por este texto).
  Future<void> text(String text, {bool replace = false});
  Future<void> enter();

  /// Abre el navegador de la tele en esa dirección.
  Future<void> openUrl(String url);

  /// El código que la tele enseña para emparejar (solo cuando [snapshot] está en [TvLink.code]).
  Future<void> submitCode(String code);
}

/// Lo que cada marca deja hacer desde el móvil (para no enseñar lo que no va a funcionar).
class TvFeatures {
  const TvFeatures({this.channelList = true, this.present = true, this.wakeOnLan = true});

  /// Si da la lista de canales.
  final bool channelList;

  /// Si se le puede presentar la pantalla del móvil desde Kyora.
  final bool present;

  /// Si se enciende con Wake-on-LAN (hace falta su MAC). Si no, se enciende con la tecla de encendido estando en reposo.
  final bool wakeOnLan;
}

TvFeatures tvFeaturesFor(String brand) => switch (brand) {
  'androidtv' => const TvFeatures(channelList: false, present: false, wakeOnLan: false),
  _ => const TvFeatures(),
};

/// Crea el controlador de una tele según su marca.
typedef TvDriverFactory = TvDriver Function(TvDevice device);

TvDriver tvDriverFor(TvDevice device) => switch (device.brand) {
  'androidtv' => AndroidTvDriver(device),
  _ => LgWebosDriver(device),
};

/// Las apps de siempre de cada marca, para cuando la tele no deja leer su lista (permisos): al menos se pueden abrir.
List<TvApp> commonTvApps(String brand) => switch (brand) {
  // en Google TV cada app se abre con su enlace
  'androidtv' => const [
    TvApp(id: 'https://www.netflix.com/title', name: 'Netflix'),
    TvApp(id: 'https://www.youtube.com', name: 'YouTube'),
    TvApp(id: 'https://app.primevideo.com', name: 'Prime Video'),
    TvApp(id: 'https://www.disneyplus.com', name: 'Disney+'),
    TvApp(id: 'spotify://', name: 'Spotify'),
    TvApp(id: 'twitch://home', name: 'Twitch'),
  ],
  _ => const [
    TvApp(id: 'netflix', name: 'Netflix'),
    TvApp(id: 'youtube.leanback.v4', name: 'YouTube'),
    TvApp(id: 'spotify-beehive', name: 'Spotify'),
    TvApp(id: 'amazon', name: 'Prime Video'),
    TvApp(id: 'com.disney.disneyplus-prod', name: 'Disney+'),
    TvApp(id: 'com.webos.app.browser', name: 'Navegador'),
  ],
};
