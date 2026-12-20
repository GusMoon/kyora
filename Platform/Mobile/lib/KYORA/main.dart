import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';
import 'data/tv/screen_cast.dart';
import 'data/tv/tv_discovery.dart';
import 'data/tv/tv_network.dart';
import 'data/tv/tv_store.dart';
import 'data/tv/wake_on_lan.dart';
import 'state/tv_directory.dart';
import 'data/data_usage.dart';
import 'data/gesture_settings.dart';
import 'data/account_backend.dart';
import 'data/app_divisions_store.dart';
import 'data/app_icons_store.dart';
import 'data/calendar_list_store.dart';
import 'data/note_store.dart';
import 'data/event_store.dart';
import 'data/speech_input.dart';
import 'data/audio_levels.dart';
import 'data/background_playback.dart';
import 'data/chat_repository.dart';
import 'data/cover_store.dart';
import 'data/control_favorites_store.dart';
import 'data/dock_store.dart';
import 'data/duration_cache.dart';
import 'data/favorites_store.dart';
import 'data/hera_chat.dart';
import 'data/installed_apps.dart';
import 'data/just_audio_engine.dart';
import 'data/agenda_store.dart';
import 'data/contacts_source.dart';
import 'data/app_lock_store.dart';
import 'data/contacts_store.dart';
import 'data/speaker.dart';
import 'data/local_notifier.dart';
import 'data/phone_notifications.dart';
import 'data/music_store.dart';
import 'data/role_cache.dart';
import 'data/server_stats.dart';
import 'data/weather_service.dart';
import 'data/weather_store.dart';
import 'state/app_lock_controller.dart';
import 'state/data_usage_controller.dart';
import 'state/app_divisions_controller.dart';
import 'state/app_icons_controller.dart';
import 'state/calendar_list_controller.dart';
import 'state/dock_controller.dart';
import 'state/vault_controller.dart';
import 'data/vault_source.dart';
import 'state/notice_center.dart';
import 'state/system_controller.dart';
import 'data/system_info.dart';
import 'state/claude_controller.dart';
import 'state/weather_controller.dart';
import 'theme.dart';
import 'ui/lock/lock_screen.dart';
import 'ui/auth_gate.dart';
import 'ui/holo/app_icon_view.dart';
import 'ui/keyboard/kyora_keyboard.dart';
import 'ui/keyboard/split_keyboard.dart';
import 'ui/notices/notice_layer.dart';
import 'ui/widgets/app_backdrop.dart';

/// El reconocimiento de voz de toda la app (uno solo: el teclado, Notes, el Chat y el asistente comparten el micrófono).
final SpeechInput appSpeech = AndroidSpeechInput();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  useCyberStyle(true); // letra condensada + mono en las pantallas que aún no son del holograma
  // Mobile va siempre en horizontal y a pantalla completa (la barra de arriba la dibuja la app)
  await SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  if (!AppConfig.isConfigured) {
    runApp(const _MissingConfigApp());
    return;
  }
  // el teclado dividido de Kyora en vez del del sistema (y «atrás» lo cierra: tiene que apuntarse antes que la app)
  KyoraKeyboard.install();
  KyoraKeyboard.instance.speech = appSpeech; // el botón de dictar del teclado
  // Todo lo que no depende de lo demás arranca a la vez (antes iba una cosa tras otra y la primera pantalla tardaba la suma de todas).
  // La sesión de audio: música (así Android sabe qué es, baja el volumen ante un aviso y la respeta en segundo plano).
  final audioReady = AudioSession.instance.then((session) => session.configure(const AudioSessionConfiguration.music()));
  // La notificación y los controles de la pantalla de bloqueo del reproductor. El servicio sigue en primer plano también en pausa
  // (si no, al pausar —una llamada, quitar los auriculares— Android lo trata como una app cualquiera y puede detenerlo).
  final backgroundReady = JustAudioBackground.init(
    androidNotificationChannelId: 'com.kyora.kyora_chat.audio',
    androidNotificationChannelName: 'Música de Mobile',
    androidNotificationIcon: 'drawable/ic_mobile_notification',
    androidNotificationOngoing: false,
    androidStopForegroundOnPause: false,
  );
  final supabaseReady = Supabase.initialize(url: AppConfig.supabaseUrl, publishableKey: AppConfig.supabaseAnonKey);
  final (store, roles, durations, favoritesStore, covers, weatherStore) = await (
    PrefsMusicStore.open(),
    PrefsRoleCache.open(),
    PrefsDurationCache.open(),
    PrefsFavoritesStore.open(),
    PrefsCoverStore.open(),
    PrefsWeatherStore.open(),
  ).wait;
  final (dockStore, vaultStore, serverStore, divisionsStore, calendarStore, iconsStore, gestures, controlFavorites) = await (
    PrefsDockStore.open(),
    PrefsVaultStore.open(),
    PrefsServerStore.open(),
    PrefsAppDivisionsStore.open(),
    PrefsCalendarListStore.open(),
    PrefsAppIconsStore.open(),
    GestureSettings.open(),
    PrefsControlFavoritesStore.open(),
  ).wait;
  await Future.wait([audioReady, backgroundReady, supabaseReady]);
  // las notificaciones del teléfono dentro de la app (la campana y las tarjetas flotantes)
  unawaited(NoticeCenter.main.connect(AndroidPhoneNotifications()));
  final favorites = FavoritesController(favoritesStore);
  // Uso de datos: con datos móviles se pausa lo que se haya elegido (Config › Uso de datos)
  final dataUsage = DataUsageController(await PrefsDataUsageStore.open());
  final weather = WeatherController(OpenMeteoWeather(), weatherStore, gate: dataUsage);
  const tvNetwork = ChannelTvNetwork();
  runApp(
    KyoraChatApp(
      repository: ChatRepository(Supabase.instance.client),
      musicStore: store,
      saver: AndroidTrackSaver(),
      roleCache: roles,
      durations: durations,
      favorites: favorites,
      covers: covers,
      weather: weather,
      dock: DockController(dockStore, AndroidInstalledApps()),
      divisions: AppDivisionsController(divisionsStore),
      calendars: CalendarListController(calendarStore),
      icons: AppIconsController(iconsStore),
      vault: VaultController(AndroidVaultSource(), vaultStore),
      serverStore: serverStore,
      gestures: gestures,
      controlFavorites: controlFavorites,
      tvDirectory: TvDirectory(
        discovery: CombinedTvDiscovery([SsdpTvDiscovery(network: tvNetwork), MdnsTvDiscovery(network: tvNetwork)]),
        store: await PrefsTvStore.open(),
      ),
      tvNetwork: tvNetwork,
      dataUsage: dataUsage,
    ),
  );
}

class KyoraChatApp extends StatefulWidget {
  const KyoraChatApp({
    super.key,
    required this.repository,
    required this.musicStore,
    required this.saver,
    required this.roleCache,
    this.durations,
    this.favorites,
    this.covers,
    this.weather,
    this.dock,
    this.divisions,
    this.calendars,
    this.icons,
    this.vault,
    this.serverStore,
    this.gestures,
    this.controlFavorites,
    this.tvDirectory,
    this.tvNetwork = const NoTvNetwork(),
    this.dataUsage,
  });

  final ChatRepository repository;
  final MusicStore musicStore;
  final TrackSaver saver;
  final RoleCache roleCache;

  final DurationCache? durations;
  final FavoritesController? favorites;
  final CoverStore? covers;

  final WeatherController? weather;

  /// Las 6 apps de la barra y todas las del teléfono, y las divisiones de la cuadrícula de apps.
  final DockController? dock;
  final AppDivisionsController? divisions;

  /// La lista de calendarios y cuáles se ven.
  final CalendarListController? calendars;

  /// El icono que se le puso a cada app (del paquete de iconos).
  final AppIconsController? icons;

  /// El Vault (carpeta del almacenamiento).
  final VaultController? vault;

  /// Los límites del plan de Supabase y los avisos de espacio ya dados (los que recuerda la Nube).
  final ServerStore? serverStore;

  /// Los ajustes de los gestos (tocar dos veces el inicio apaga la pantalla).
  final GestureSettings? gestures;

  /// Las apps favoritas del Control (salen primero en su lista).
  final ControlFavoritesStore? controlFavorites;

  /// Las televisiones de la casa (las que se recuerdan y la búsqueda en la Wi-Fi).
  final TvDirectory? tvDirectory;

  /// Lo que la red de Android pide para encender y encontrar teles.
  final TvNetwork tvNetwork;

  /// Uso de datos (qué se pausa con datos móviles).
  final DataUsageController? dataUsage;

  @override
  State<KyoraChatApp> createState() => _KyoraChatAppState();
}

class _KyoraChatAppState extends State<KyoraChatApp> {
  /// El estado del teléfono (la barra de arriba y el reactor).
  final SystemController _system = SystemController(AndroidSystemInfo());

  /// El PIN de la app: encima de todo (también de la pantalla de entrada).
  final AppLockController _lock = AppLockController(LazyAppLockStore(PrefsAppLockStore.open));

  /// «¿Olvidaste el PIN?»: entra con la cuenta y su contraseña; solo vale **la cuenta de este teléfono** (la que tiene sesión o, sin sesión,
  /// la última que entró). Si es otra, se sale de ella y no se quita el PIN.
  Future<bool> _checkPassword(String identifier, String password) async {
    final account = widget.repository;
    final expected = account.userId ?? (await widget.roleCache.readLast())?.userId;
    if (expected == null) return false;
    await account.signIn(identifier, password);
    if (account.userId == expected) return true;
    await account.signOut();
    return false;
  }

  @override
  void dispose() {
    _system.dispose();
    _lock.dispose();
    super.dispose();
  }

  /// Los interruptores de los gestos, para toda la app (Configuración › Gestos).
  Widget _gestures(Widget child) => widget.gestures == null ? child : GestureScope(settings: widget.gestures!, child: child);

  @override
  Widget build(BuildContext context) {
    // el holograma va siempre en su azul (ya no se tiñe con la portada de lo que suena)
    return MaterialApp(
        title: 'Kyora Mobile',
        debugShowCheckedModeBanner: false,
        scrollBehavior: const MobileScrollBehavior(),
        theme: buildAccentTheme(holoBlue),
        themeMode: ThemeMode.dark,
        // de dentro afuera: la app, las tarjetas de los avisos (debajo del PIN: con la app bloqueada no se ven), el PIN y, encima de todo,
        // el teclado dividido (también escribe el PIN)
        builder: (context, child) => _gestures(AppIconsScope(
          notifier: widget.icons,
          child: AppBackdrop(
            child: SplitKeyboardHost(
              child: AppLockGate(
                controller: _lock,
                escapes: LockEscapes(openAppDetails: _system.openAppDetails, chooseLauncher: widget.dock?.chooseLauncher, checkPassword: _checkPassword),
                child: NoticeHost(apps: widget.dock, child: child ?? const SizedBox.shrink()),
              ),
            ),
          ),
        )),
        home: AuthGate(
        account: widget.repository,
        chat: widget.repository,
        music: widget.repository,
        musicStore: widget.musicStore,
        saver: widget.saver,
        roleCache: widget.roleCache,
        engine: JustAudioEngine.new,
        admin: widget.repository,
        durations: widget.durations,
        favorites: widget.favorites,
        covers: widget.covers,
        weather: widget.weather,
        dock: widget.dock,
        divisions: widget.divisions,
        calendars: widget.calendars,
        bridge: widget.repository,
        speech: appSpeech,
        speaker: AndroidSpeaker(),
        eventBackend: widget.repository.eventBackend,
        eventStore: PrefsEventStore.open,
        noteStore: PrefsNoteStore.open,
        agendaStore: PrefsAgendaStore.open,
        contacts: AndroidContactsSource(),
        contactsStore: PrefsContactsStore.open,
        family: SupabaseHeraChat(Supabase.instance.client),
        system: _system,
        vault: widget.vault,
        server: widget.repository,
        cloud: widget.repository,
        serverStore: widget.serverStore,
        controlFavorites: widget.controlFavorites,
        tvDirectory: widget.tvDirectory,
        screenCast: widget.tvDirectory == null ? const NoScreenCast() : const ChannelScreenCast(),
        tvWaker: UdpWaker(broadcast: widget.tvNetwork.broadcast),
        gestures: widget.gestures,
        dataUsage: widget.dataUsage,
        background: AndroidBackgroundPlayback(),
        levels: AndroidAudioLevels(),
        notifier: AndroidLocalNotifier(),
        claudeStore: PrefsClaudeStore(),
        keepAlive: AndroidListenService(),
        passwords: widget.repository.passwordBackend,
        appLock: _lock,
      ),
    );
  }
}

/// Se ve solo si la app se compiló sin los datos de Supabase (falta env.json).
class _MissingConfigApp extends StatelessWidget {
  const _MissingConfigApp();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: buildTheme(),
      builder: (context, child) => AppBackdrop(child: child ?? const SizedBox.shrink()),
      home: const Scaffold(
        body: Padding(
          padding: EdgeInsets.all(28),
          child: Center(
            child: Text(
              'Esta app se compiló sin los datos de Supabase.\n\n'
              'Ejecuta Scripts\\Mobile\\preparar_movil.bat (crea Platform\\Mobile\\env.json desde Server\\supabase\\.env) y vuelve a compilarla.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    );
  }
}
