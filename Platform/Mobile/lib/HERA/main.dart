/// Arranque de **HERA**, la app de Kyora para la familia y los amigos (flavor `hera`). Aquí se arma con qué habla de verdad:
///
/// `flutter run --flavor hera -t lib/hera/main.dart --dart-define-from-file=env.json`
library;

import 'package:audio_session/audio_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../kyora/config.dart';
import '../kyora/data/appLockStore.dart';
import '../kyora/data/backgroundPlayback.dart';
import '../kyora/data/chatRepository.dart';
import '../kyora/data/durationCache.dart';
import '../kyora/data/heraChat.dart';
import '../kyora/data/installedApps.dart';
import '../kyora/data/justAudioEngine.dart';
import '../kyora/data/localNotifier.dart';
import '../kyora/data/locationSharing.dart';
import '../kyora/data/musicStore.dart';
import '../kyora/data/phoneNotifications.dart';
import '../kyora/data/systemInfo.dart';
import '../kyora/data/tv/tvDiscovery.dart';
import '../kyora/data/tv/tvNetwork.dart';
import '../kyora/data/tv/tvStore.dart';
import '../kyora/data/tv/wakeOnLan.dart';
import '../kyora/data/vaultSource.dart';
import '../kyora/data/weatherService.dart';
import '../kyora/data/weatherStore.dart';
import '../kyora/state/claudeController.dart' show AndroidListenService;
import '../kyora/state/tvDirectory.dart';
import 'app.dart';
import 'data/location.dart';
import 'data/store.dart';
import 'state/heraState.dart';
import 'theme/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(heraOverlay);

  if (!AppConfig.isConfigured) {
    runApp(const _Broken('Falta la configuración: compila HERA con docs/scripts/mobile/compilarHera.bat (usa env.json).'));
    return;
  }

  try {
    runApp(HeraApp(services: await _services()));
  } on Object catch (e) {
    runApp(_Broken('No se pudo arrancar HERA.\n\n$e'));
  }
}

Future<HeraServices> _services() async {
  await Supabase.initialize(url: AppConfig.supabaseUrl, publishableKey: AppConfig.supabaseAnonKey);
  final client = Supabase.instance.client;

  final session = await AudioSession.instance;
  await session.configure(const AudioSessionConfiguration.music());
  await JustAudioBackground.init(
    androidNotificationChannelId: 'com.kyora.hera.audio',
    androidNotificationChannelName: 'Música de HERA',
    androidNotificationIcon: 'drawable/ic_hera_foreground',
    androidNotificationOngoing: false,
    androidStopForegroundOnPause: false,
  );

  final repository = ChatRepository(client);
  final notifier = AndroidLocalNotifier();
  const network = ChannelTvNetwork();

  return HeraServices(
    account: repository,
    chat: SupabaseHeraChat(client),
    music: repository,
    musicStore: await PrefsMusicStore.open(),
    saver: AndroidTrackSaver(),
    engine: JustAudioEngine.new,
    background: AndroidBackgroundPlayback(),
    durations: await PrefsDurationCache.open(),
    store: await PrefsHeraStore.open(),
    vault: AndroidVaultSource(),
    system: AndroidSystemInfo(),
    apps: AndroidInstalledApps(),
    lockStore: await PrefsAppLockStore.open(),
    notifier: notifier,
    alarms: notifier,
    listen: AndroidListenService(),
    tvDirectory: TvDirectory(
      discovery: CombinedTvDiscovery([SsdpTvDiscovery(network: network), MdnsTvDiscovery(network: network)]),
      store: await PrefsTvStore.open(),
    ),
    tvWaker: UdpWaker(broadcast: network.broadcast),
    locationDevice: const AndroidLocationDevice(url: AppConfig.supabaseUrl, apiKey: AppConfig.supabaseAnonKey),
    locationBackend: SupabaseLocationSharing(client),
    phone: AndroidPhoneNotifications(),
    weather: OpenMeteoWeather(extended: true),
    weatherStore: await PrefsWeatherStore.open(),
    downloadDir: () async => '${(await getApplicationSupportDirectory()).path}/chat',
    cacheDir: () async => (await getTemporaryDirectory()).path,
  );
}

/// Cuando falta la configuración o algo no arranca: se dice qué pasa en vez de quedarse en blanco.
class _Broken extends StatelessWidget {
  const _Broken(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => MaterialApp(
    theme: heraTheme(),
    home: Scaffold(
      body: Center(
        child: Padding(padding: const EdgeInsets.all(28), child: Text(message, textAlign: TextAlign.center, style: hBody(14))),
      ),
    ),
  );
}
