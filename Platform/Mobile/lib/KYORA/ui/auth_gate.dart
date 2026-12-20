import 'package:path_provider/path_provider.dart';
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../data/account_backend.dart';
import '../data/gesture_settings.dart';
import '../data/admin_backend.dart';
import '../data/audio_engine.dart';
import '../data/audio_levels.dart';
import '../data/background_playback.dart';
import '../data/chat_backend.dart';
import '../data/claude_model_store.dart';
import '../data/data_usage.dart';
import '../data/cloud_files.dart';
import '../data/cover_store.dart';
import '../data/duration_cache.dart';
import '../data/favorites_store.dart';
import '../data/music_backend.dart';
import '../data/music_store.dart';
import '../data/agenda_store.dart';
import '../data/speaker.dart';
import '../data/contacts_source.dart';
import '../data/contacts_store.dart';
import '../data/alarm_scheduler.dart';
import '../data/local_notifier.dart';
import '../data/server_stats.dart';
import '../models/profile.dart';
import '../state/app_divisions_controller.dart';
import '../data/bridge_backend.dart';
import '../data/control_link.dart';
import '../data/calendar_list_store.dart';
import '../data/event_store.dart';
import '../data/note_store.dart';
import '../models/note.dart';
import '../state/notes_controller.dart';
import '../data/speech_input.dart';
import '../data/sync_rows.dart';
import '../models/event.dart';
import '../state/bridge_controller.dart';
import '../data/control_favorites_store.dart';
import '../state/control_controller.dart';
import '../state/calendar_list_controller.dart';
import '../state/agenda_controller.dart';
import '../voice/voice_assistant.dart';
import '../state/app_lock_controller.dart';
import '../state/data_usage_controller.dart';
import '../state/contacts_controller.dart';
import '../state/chat_controller.dart';
import '../state/event_controller.dart';
import '../state/claude_controller.dart';
import '../state/cloud_controller.dart';
import '../state/dock_controller.dart';
import '../state/local_music_controller.dart';
import '../state/music_controller.dart';
import '../state/player_controller.dart';
import '../state/presence_beat.dart';
import '../state/users_controller.dart';
import '../state/server_controller.dart';
import '../state/system_controller.dart';
import '../state/vault_controller.dart';
import '../state/weather_controller.dart';
import '../data/password_vault.dart';
import '../theme.dart';
import 'calendar/calendar_section.dart';
import 'chat/chat_section.dart';
import 'chat/contacts_pane.dart';
import 'config/config_section.dart';
import '../data/tv/screen_cast.dart';
import '../data/tv/tv_discovery.dart';
import '../data/tv/tv_driver.dart';
import '../data/tv/wake_on_lan.dart';
import '../state/tv_directory.dart';
import 'control/control_hub.dart';
import 'holo/holo_icons.dart';
import 'mobile_shell.dart';
import 'login_page.dart';
import 'music/music_section.dart';
import 'notes/notes_section.dart';
import 'server/server_section.dart';
import '../data/hera_chat.dart';
import '../state/family_controller.dart';
import 'chat/family_section.dart';

/// La puerta de entrada. Mobile es la app del administrador: sin una sesión de administrador verificado solo se ve el acceso. Si su sesión
/// caduca sola, lo abierto sigue (la música que ya suena, el Vault) y Config lo avisa. Con sesión se abre el contenedor (`MobileShell`) con sus
/// secciones: Calendar · Notes · Music · Server · Chat · Config. Con sesión también arranca la música: las canciones que lleguen se guardan solas
/// aunque estés en otra sección.
class AuthGate extends StatefulWidget {
  const AuthGate({
    super.key,
    required this.account,
    required this.chat,
    required this.music,
    required this.musicStore,
    required this.saver,
    required this.roleCache,
    required this.engine,
    this.admin,
    this.durations,
    this.favorites,
    this.covers,
    this.levels,
    this.passwords,
    this.server,
    this.cloud,
    this.serverStore,
    this.controlFavorites,
    this.notifier,
    this.background,
    this.weather,
    this.dock,
    this.system,
    this.vault,
    this.divisions,
    this.bridge,
    this.controlLink = const SocketControlLink(),
    this.tvDirectory,
    this.screenCast = const NoScreenCast(),
    this.tvDriverFactory,
    this.tvWaker,
    this.speech,
    this.speaker,
    this.eventBackend,
    this.eventStore,
    this.noteStore,
    this.agendaStore,
    this.contacts,
    this.contactsStore,
    this.family,
    this.appLock,
    this.calendars,
    this.now,
    this.claudeStore,
    this.keepAlive,
    this.gestures,
    this.dataUsage,
  });

  final AccountBackend account;
  final ChatBackend chat;
  final MusicBackend music;
  final MusicStore musicStore;
  final TrackSaver saver;
  final RoleCache roleCache;

  /// Crea el motor de audio del reproductor (el real usa `just_audio`; los tests, uno falso).
  final AudioEngine Function() engine;

  /// La presencia (el latido «sigo aquí») y lo que el administrador hace con las cuentas. Sin esto no hay latido ni panel «Usuarios».
  final AdminBackend? admin;

  /// Lo que duran las canciones, recordado en el teléfono (sin esto solo se recuerda mientras la app está abierta).
  final DurationCache? durations;

  /// Las canciones favoritas (los corazones). Sin esto no hay corazones.
  final FavoritesController? favorites;

  /// Las imágenes elegidas para las canciones enviadas, recordadas en el teléfono.
  final CoverStore? covers;

  /// De dónde se lee el sonido, para el círculo del disco.
  final AudioLevels? levels;

  /// La bóveda de contraseñas en Supabase. Sin esto no hay sección «Contraseñas».
  final PasswordBackend? passwords;

  /// Supabase para medir cuánto ocupa el proyecto (la Nube lo enseña y avisa al llegar al 80 %) y para listar y borrar los archivos del servidor.
  /// Sin esto la Nube no tiene esas partes. `serverStore` recuerda los límites y los avisos (sin él, solo mientras la app esté abierta).
  final ServerBackend? server;
  final CloudBackend? cloud;
  final ServerStore? serverStore;

  /// Las apps favoritas del Control (sin esto, solo mientras la app esté abierta).
  final ControlFavoritesStore? controlFavorites;

  /// El aviso del teléfono cuando el servidor se está llenando. Sin esto el aviso solo se ve dentro de la app.
  final LocalNotifier? notifier;

  /// Dónde se guarda la agenda del teléfono (tareas, recordatorios y hábitos). Sin él, en memoria.
  final Future<AgendaStore> Function()? agendaStore;

  /// La agenda de contactos del teléfono (Chat → Contactos). Sin ella, el Chat es solo «Trabajo». `contactsStore` recuerda el prefijo del
  /// país y qué contacto es qué cuenta de Kyora (sin él, en memoria).
  final ContactsSource? contacts;
  final Future<ContactsStore> Function()? contactsStore;

  /// El chat familiar (las personas que usan HERA). Sin él, no hay sección «Familia».
  final HeraChatBackend? family;

  /// El PIN de la app (lo pone `main.dart` encima de todo); aquí solo para Config → Bloqueo.
  final AppLockController? appLock;

  /// Dónde se recuerda si los álbumes se ven en pila o en cuadrícula.


  /// Lo que mantiene la música sonando en segundo plano (red despierta, permiso de notificaciones) y el estado de la batería (Ajustes).
  final BackgroundPlayback? background;

  /// El clima de Inicio y su ciudad. Sin esto no hay tarjeta del clima ni ficha «Clima».
  final WeatherController? weather;


  /// Las 6 apps de la barra de abajo y todas las del teléfono. Sin esto no hay barra ni cuadrícula de apps.
  final DockController? dock;

  /// El estado del teléfono para Inicio (batería, memoria, almacenamiento y Wi-Fi). Sin esto esos paneles dicen que no hay.
  final SystemController? system;

  /// El Vault: una carpeta del almacenamiento para ver sus archivos e imágenes (la sección «Vault»). Sin esto la sección no sale.
  final VaultController? vault;

  /// El puente con la PC (si está encendida, qué hace Claude Code, prompts y permisos). Sin esto el Chat solo enseña los avisos.
  final BridgeBackend? bridge;

  /// Cómo habla el Control con la PC por la Wi-Fi (en las pruebas, uno falso).
  final ControlLink controlLink;

  /// Las televisiones de la casa (las que se recuerdan y la búsqueda en la Wi-Fi). Sin esto, el Control solo enseña la PC.
  final TvDirectory? tvDirectory;

  /// Mostrar la pantalla del móvil en la tele (Transmitir del sistema y el espejo de Kyora).
  final ScreenCast screenCast;

  /// Cómo se habla con cada tele y cómo se enciende (en las pruebas, falsos).
  final TvDriverFactory? tvDriverFactory;
  final TvWaker? tvWaker;

  /// De dónde sale el dictado de prompts. Sin esto no hay micrófono en el Chat.
  final SpeechInput? speech;

  /// La voz que contesta los comandos de voz. Sin ella, las respuestas solo se leen.
  final Speaker? speaker;

  /// Los eventos del calendario en Supabase (`events`) y dónde se guardan en el teléfono (uno por cuenta). Sin el primero el calendario es
  /// solo local; sin el segundo, solo mientras la app esté abierta.
  final RowBackend<CalendarEvent>? eventBackend;
  final Future<EventStore> Function(String owner)? eventStore;

  /// Dónde se guardan las notas en el teléfono (una lista por cuenta). Sin esto, solo mientras la app esté abierta.
  final Future<NoteStore> Function(String owner)? noteStore;

  /// La lista de calendarios (Personal, Trabajo…) y cuáles se ven. Sin esto, la de siempre en memoria.
  final CalendarListController? calendars;

  /// Las divisiones de la cuadrícula de apps (deslizar hacia arriba). Sin esto se recuerdan solo mientras la app esté abierta.
  final AppDivisionsController? divisions;

  /// El reloj de la barra de arriba (en las pruebas, uno fijo).
  final DateTime Function()? now;

  /// Hasta qué aviso de Claude Code ya se vio y si Mobile se queda escuchando (sin esto, solo mientras la app esté abierta).
  final ClaudeStore? claudeStore;

  /// El servicio de Android que mantiene a Mobile escuchando los avisos en segundo plano. Sin esto solo llegan con la app viva.
  final ListenService? keepAlive;

  /// Los ajustes de los gestos (tocar dos veces el inicio apaga la pantalla). Sin esto, encendido mientras la app está abierta.
  final GestureSettings? gestures;

  /// Uso de datos: qué se pausa con datos móviles. Sin esto, nada se pausa.
  final DataUsageController? dataUsage;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> with WidgetsBindingObserver {
  MusicController? _music;
  PlayerController? _player;
  LocalMusicController? _local;

  ServerController? _server;
  CloudController? _cloud;
  UsersController? _users;

  late final DurationCache _durations = widget.durations ?? MemoryDurationCache();

  /// La persona pidió cerrar sesión (Ajustes o la pantalla de error): ahí sí se para la música. Si la sesión caduca sola (Supabase no
  /// pudo renovarla al volver a la app) la música sigue sonando y todo sigue abierto: Configuración avisa de que hay que volver a entrar.
  bool _signingOut = false;

  /// La sesión se perdió sola (no la cerró la persona). Configuración lo avisa para que vuelva a entrar y se retome la sincronización.
  final ValueNotifier<bool> _expired = ValueNotifier<bool>(false);

  /// De quién es lo que hay abierto: si entra otra cuenta, no se hereda lo de la anterior.
  String? _owner;

  StreamSubscription<void>? _authSub;

  /// Los avisos de Claude Code (la sección «Claude»): viven toda la sesión, para notificar aunque la pantalla no esté abierta.
  ClaudeController? _claude;

  /// Tocar una notificación de Claude abre su sección.
  late final Stream<String>? _claudeTaps =
      widget.notifier?.taps.where((payload) => payload == ClaudeController.tapPayload).map((_) => 'chat');


  DataGate get _gate => widget.dataUsage ?? DataGate.open;

  /// El latido de presencia: con sesión, cada 30 s le dice al servidor que sigues aquí.
  late final PresenceBeat? _presence = widget.admin == null ? null : PresenceBeat(widget.admin!, gate: _gate);

  /// Por qué se echó a la última cuenta que intentó entrar (no es de esta app); lo enseñan el acceso y Ajustes hasta el siguiente intento.
  final ValueNotifier<String?> _accessNotice = ValueNotifier<String?>(null);

  /// Ya se está echando a una cuenta que no puede entrar (para no repetirlo en cada repintado).
  bool _rejecting = false;

  // Lo del servidor habla con Supabase a través de estas puertas: sin sesión no llaman a nadie.
  late final ServerBackend? _serverGate = widget.server == null ? null : _GatedServer(widget.server!, widget.account);
  late final CloudBackend? _cloudGate = widget.cloud == null ? null : _GatedCloud(widget.cloud!, widget.account);
  late final PasswordBackend? _passwordsGate = widget.passwords == null ? null : _GatedPasswords(widget.passwords!, widget.account);

  @override
  void initState() {
    super.initState();
    _authSub = widget.account.authChanges.listen((_) => _onAuth());
    WidgetsBinding.instance.addObserver(this);
    // la agenda vuelve a programar sus avisos al abrir la app (por si el sistema los perdió)
    if (widget.agendaStore != null) unawaited(_agenda.start());
    if (widget.account.signedIn) _presence?.start();
    // la red que lee el sistema alimenta el ahorro de datos; al dejar de estar en pausa algo, se pone al día
    widget.system?.addListener(_networkChanged);
    widget.dataUsage?.addListener(_dataChanged);
    _pausedBefore = {...?widget.dataUsage?.paused};
    _networkChanged();
  }

  Set<DataUse> _pausedBefore = const {};

  void _networkChanged() => widget.dataUsage?.network(widget.system?.stats);

  /// Lo que estaba en pausa y ya no (volvió el Wi-Fi o se permitió): se pone al día en seguida.
  void _dataChanged() {
    final usage = widget.dataUsage;
    if (usage == null) return;
    final now = {...usage.paused};
    final lifted = _pausedBefore.difference(now);
    _pausedBefore = now;
    if (lifted.isEmpty || !widget.account.signedIn) return;
    if (lifted.contains(DataUse.server)) {
      unawaited(_server?.measure());
      if (_cloud != null) unawaited(_cloud!.load());
    }
    if (lifted.contains(DataUse.music)) unawaited(_music?.refresh());
    if (lifted.contains(DataUse.claude)) {
      unawaited(_claude?.start());
      unawaited(_bridgeCtl?.refresh());
    }
    if (lifted.contains(DataUse.sync)) unawaited(_events?.sync());
    if (lifted.contains(DataUse.weather)) unawaited(widget.weather?.refresh());
    if (lifted.contains(DataUse.presence)) {
      _presence?.nudge();
      unawaited(_users?.refresh(quiet: true));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // al volver a la app se vuelve a medir el servidor (por si se llenó mientras tanto)
    if (state == AppLifecycleState.resumed && widget.account.signedIn) {
      unawaited(_server?.measure());
      unawaited(_claude?.catchUp());
      _presence?.nudge();
    }
  }

  /// La sesión cambió: al entrar se conecta la música de la PC y se sincroniza; al salir (o caducar) se pausa lo del servidor.
  void _onAuth() {
    if (!mounted) return;
    final account = widget.account;
    if (account.signedIn) {
      _expired.value = false;
      _accessNotice.value = null; // un intento nuevo: el aviso del anterior ya no vale
      _presence?.start();
      unawaited(_music?.connect());
      unawaited(_server?.measure());
      return;
    }
    _presence?.stop();
    _rejecting = false;
    if (_signingOut) {
      // la persona cerró sesión: se para lo que suena y se cierra lo abierto (se vuelve a abrir, ya sin servidor, al reconstruir)
      _signingOut = false;
      _expired.value = false;
      _owner = null;
      _stopMusic();
    } else {
      _expired.value = true;
      unawaited(_music?.disconnect());
    }
  }

  /// Si ya se le dijo a Android si Mobile puede ser la pantalla de inicio (`null` = aún no).
  bool? _launcherAllowed;

  /// Mobile solo se ofrece como pantalla de inicio con la sesión del administrador. Solo se avisa a Android cuando eso cambia.
  void _allowLauncher(bool allowed) {
    if (_launcherAllowed == allowed) return;
    _launcherAllowed = allowed;
    unawaited(widget.dock?.allowLauncher(allowed));
  }

  /// Por qué esta cuenta no puede entrar, o `null` si puede: solo administradores verificados.
  String? _rejection(Role role, bool verified) {
    if (role != Role.admin) return 'Mobile es solo para cuentas de administrador.';
    if (!verified) return 'Esta cuenta de administrador aún no está verificada.';
    return null;
  }

  /// Echa a la cuenta que acaba de entrar y no es de esta app: cierra su sesión y deja el motivo en [_accessNotice].
  void _reject(String reason) {
    if (_rejecting) return;
    _rejecting = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _accessNotice.value = reason;
      unawaited(_signOut().catchError((Object _) {})); // sin red no se pudo cerrar: la pantalla ya no la deja pasar
    });
  }

  Future<void> _signOut() {
    _signingOut = true;
    return widget.account.signOut();
  }

  /// Abre el acceso desde Configuración. Se cierra solo al entrar.
  Future<void> _openLogin(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => _LoginRoute(account: widget.account)),
  );

  /// Lo que ocupa el servidor de esta sesión: se abre una vez, mide al abrir, al volver a la app y cada 30 min, y avisa al llegar al 80 %.
  ServerController? _serverController() {
    final backend = _serverGate;
    if (backend == null) return null;
    return _server ??= ServerController(backend, widget.serverStore ?? MemoryServerStore(), notifier: widget.notifier, gate: _gate)..start().ignore();
  }

  /// El panel «Usuarios» del administrador (quién está en línea, crear cuentas...). Sin la parte de administración no hay panel.
  UsersController? _usersController() {
    final backend = widget.admin;
    if (backend == null) return null;
    return _users ??= UsersController(backend, gate: _gate);
  }

  /// El puente con la PC: vive toda la sesión (así el estado de la PC y las peticiones están al día al abrir el Chat).
  BridgeController? _bridgeCtl;

  BridgeController? _bridgeController() {
    final backend = widget.bridge;
    if (backend == null) return null;
    return _bridgeCtl ??= BridgeController(backend, gate: _gate);
  }

  /// El Control de la PC por la Wi-Fi: se conecta solo con la sección abierta; la dirección sale del latido de la PC.
  ControlController? _controlCtl;

  /// Las teles: las que da el widget o, sin ellas, un directorio que no busca nada.
  late final TvDirectory _tvs = widget.tvDirectory ?? TvDirectory(discovery: const NoTvDiscovery());

  ControlController _controlController(BridgeController bridge) =>
      _controlCtl ??= ControlController(
        widget.controlLink,
        address: () => bridge.pcOnline ? bridge.pc?.lan : null,
        favoritesStore: widget.controlFavorites,
      );

  /// Los eventos de la cuenta abierta (se crean al abrir el calendario y viven toda la sesión).
  EventController? _events;
  late final CalendarListController _calendarList = widget.calendars ?? CalendarListController(MemoryCalendarListStore());

  /// La agenda del teléfono (no depende de la cuenta: no sale del teléfono). Sus avisos los programa el notificador.
  late final AgendaController _agenda = AgendaController(
    widget.agendaStore == null ? MemoryAgendaStore() : LazyAgendaStore(widget.agendaStore!),
    alarms: widget.notifier is AlarmScheduler ? widget.notifier! as AlarmScheduler : null,
  )..start().ignore();

  /// Los contactos del teléfono: viven toda la sesión (así no se vuelve a leer la agenda cada vez que se abre el Chat). Quién tiene Kyora lo
  /// dice `list_presence` (solo para el administrador).
  ContactsController? _contactsCtl;
  final _claudeModels = PrefsClaudeModelStore();

  FamilyController? _familyCtl;

  FamilyController? _familyController() {
    final backend = widget.family;
    if (backend == null) return null;
    // escucha desde el principio: así avisa aunque la sección no se haya abierto
    return _familyCtl ??= FamilyController(
      backend,
      notifier: widget.notifier,
      downloadDir: () async => '${(await getApplicationSupportDirectory()).path}/familia',
    )..start();
  }

  ContactsController? _contactsController() {
    final source = widget.contacts;
    if (source == null) return null;
    final admin = widget.admin;
    return _contactsCtl ??= ContactsController(
      source,
      store: widget.contactsStore == null ? MemoryContactsStore() : LazyContactsStore(widget.contactsStore!),
      presence: admin == null
          ? null
          : () async {
              if (!_gate.allows(DataUse.presence)) throw const ChatException(DataGate.pausedText);
              return admin.listPresence();
            },
    );
  }

  EventController _eventController(String owner) {
    final existing = _events;
    if (existing != null) return existing;
    final opener = widget.eventStore;
    final store = opener == null ? MemoryEventStore() : _DeferredEventStore(opener(owner));
    final backend = widget.eventBackend == null ? null : _GatedRows<CalendarEvent>(widget.eventBackend!, widget.account);
    return _events = EventController(store, backend, gate: _gate)..start().ignore();
  }

  /// Las notas de la cuenta abierta (solo en el teléfono; subir una al servidor usa la nube).
  NotesController? _notes;

  NotesController _notesController(String owner, CloudController? cloud) {
    final existing = _notes;
    if (existing != null) return existing;
    final opener = widget.noteStore;
    final store = opener == null ? MemoryNoteStore() : _DeferredNoteStore(opener(owner));
    return _notes = NotesController(store, server: cloud == null ? null : CloudNoteServer(cloud))..start().ignore();
  }

  /// La conversación con la PC (enviar archivos desde el Server): vive toda la sesión, así lo pendiente sigue enviándose al salir de la sección.
  ChatController? _pcChat;

  ChatController _pcChatController() => _pcChat ??= ChatController(widget.chat)..start().ignore();

  ClaudeController _claudeController() => _claude ??=
      ClaudeController(widget.chat, widget.claudeStore ?? MemoryClaudeStore(), notifier: widget.notifier, keepAlive: widget.keepAlive, gate: _gate)
        ..start().ignore();

  CloudController? _cloudController() {
    final backend = _cloudGate;
    if (backend == null) return null;
    return _cloud ??= CloudController(backend, gate: _gate);
  }

  MusicController _musicController() {
    final existing = _music;
    if (existing != null) return existing;
    final created = MusicController(widget.music, widget.musicStore, widget.saver, gate: _gate);
    _music = created;
    created.start(remote: widget.account.signedIn); // sin sesión solo lo local
    return created;
  }

  PlayerController _playerController(LocalMusicController local) {
    final existing = _player;
    if (existing != null) return existing;
    final created = PlayerController(widget.music, widget.engine(), durations: _durations, art: local, levels: widget.levels, hooks: widget.background, gate: _gate);
    _player = created;
    return created;
  }

  LocalMusicController _localController(MusicController music) =>
      _local ??= LocalMusicController(music, widget.saver, durations: _durations, covers: widget.covers)..refresh();

  void _stopMusic() {
    _player?.dispose(); // al cerrar sesión la música se para
    _player = null;
    _local?.dispose();
    _local = null;
    _music?.dispose();
    _music = null;
    _server?.dispose();
    _server = null;
    _cloud?.dispose();
    _cloud = null;
    _users?.dispose();
    _users = null;
    _pcChat?.dispose();
    _pcChat = null;
    _events?.dispose();
    _events = null;
    _notes?.dispose();
    _notes = null;
    _controlCtl?.dispose();
    _controlCtl = null;
    _bridgeCtl?.dispose();
    _bridgeCtl = null;
    _claude?.dispose(); // también deja de escuchar en segundo plano
    _claude = null;
    _familyCtl?.dispose();
    _familyCtl = null;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.system?.removeListener(_networkChanged);
    widget.dataUsage?.removeListener(_dataChanged);
    unawaited(_authSub?.cancel());
    _expired.dispose();
    _accessNotice.dispose();
    _presence?.stop();
    _stopMusic();
    if (widget.tvDirectory == null) _tvs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final account = widget.account;
    return StreamBuilder<void>(
      stream: account.authChanges,
      builder: (context, _) {
        return _RoleResolver(
          key: const ValueKey('role-resolver'),
          account: account,
          cache: widget.roleCache,
          onSignOut: _signOut,
          builder: (context, role, username, ownerId, verified) {
            if (_owner != null && _owner != ownerId) _stopMusic(); // otra cuenta: empieza de cero
            _owner = ownerId;
            final signedIn = account.signedIn;
            final rejection = signedIn ? _rejection(role, verified) : null;
            if (rejection != null) _reject(rejection);
            // Solo el administrador verificado ve la app. Si su sesión caducó sola (no la cerró él) sigue lo que tenía abierto.
            final admin = rejection == null && role == Role.admin && verified && (signedIn || _expired.value);
            _allowLauncher(admin);
            if (!admin) {
              // sin un administrador con sesión: solo el acceso (correo y contraseña). Nada de lo demás se abre.
              return LoginPage(key: const ValueKey('admin-login'), onSignIn: account.signIn, notice: _accessNotice);
            }
            final music = _musicController();
            final local = _localController(music);
            final player = _playerController(local);
            final server = _serverController();
            final cloud = _cloudController();
            final claude = _claudeController();
            // el puente con la PC: dice si está encendida (la ficha Control solo sale entonces)
            final bridge = _bridgeController();
            if (bridge != null) unawaited(bridge.start());
            return MobileShell(
              key: ValueKey('home-$ownerId'),
              canExit: () => !(widget.dock?.isLauncher ?? false),
              dock: widget.dock,
              divisions: widget.divisions,
              player: player,
              system: widget.system,
              weather: widget.weather,
              server: server,
              gestures: widget.gestures,
              dataUsage: widget.dataUsage,
              requests: _claudeTaps,
              now: widget.now,
              speech: widget.speech,
              speaker: widget.speaker,
              voice: VoiceAssistant(VoiceTools(system: widget.system, weather: widget.weather, player: player, agenda: _agenda, dock: widget.dock), now: widget.now),
              sections: [
                ShellSection(
                  id: 'calendar',
                  label: 'Calendar',
                  glyph: HoloGlyph.calendar,
                  builder: (_) => CalendarSection(events: _eventController(ownerId), calendars: _calendarList, agenda: _agenda, weather: widget.weather, now: widget.now),
                ),
                ShellSection(
                  id: 'notes',
                  label: 'Notes',
                  glyph: HoloGlyph.notes,
                  builder: (_) => NotesSection(notes: _notesController(ownerId, cloud), speech: widget.speech, now: widget.now),
                ),
                ShellSection(
                  id: 'music',
                  label: 'Music',
                  glyph: HoloGlyph.music,
                  builder: (_) => MusicSection(controller: music, player: player, local: local, favorites: widget.favorites),
                ),
                ShellSection(
                  id: 'files',
                  label: 'Archivos',
                  glyph: HoloGlyph.folder,
                  builder: (context) => ServerSection(
                    focus: ServerFocus.local,
                    account: account,
                    server: server,
                    cloud: cloud,
                    vault: widget.vault,
                    chat: _pcChatController(),
                    player: player,
                    system: widget.system,
                    onSignIn: () => _openLogin(context),
                  ),
                ),
                ShellSection(
                  id: 'server',
                  label: 'Servidor',
                  glyph: HoloGlyph.server,
                  builder: (context) => ServerSection(
                    focus: ServerFocus.cloud,
                    account: account,
                    server: server,
                    cloud: cloud,
                    vault: widget.vault,
                    chat: _pcChatController(),
                    player: player,
                    system: widget.system,
                    onSignIn: () => _openLogin(context),
                  ),
                ),
                ShellSection(id: 'chat', label: 'Claude', glyph: HoloGlyph.chat, builder: (_) => ChatSection(controller: claude, bridge: bridge, speech: widget.speech, now: widget.now, models: _claudeModels)),
                if (_familyController() case final family?)
                  ShellSection(id: 'family', label: 'Familia', glyph: HoloGlyph.user, builder: (_) => FamilySection(controller: family)),
                if (_contactsController() case final contacts?)
                  ShellSection(id: 'contacts', label: 'Contactos', glyph: HoloGlyph.users, builder: (_) => ContactsSection(controller: contacts)),
                ShellSection(
                  id: 'config',
                  label: 'Config',
                  glyph: HoloGlyph.config,
                  builder: (context) => ConfigSection(
                    music: music,
                    role: role,
                    username: username,
                    onSignOut: _signOut,
                    account: account,
                    expired: _expired,
                    onSignIn: () => _openLogin(context),
                    background: widget.background,
                    weather: widget.weather,
                    dock: widget.dock,
                    server: server,
                    users: _usersController(),
                    vault: widget.vault,
                    passwords: _passwordsGate,
                    gestures: widget.gestures,
                    system: widget.system,
                    contacts: _contactsController(),
                    appLock: widget.appLock,
                    dataUsage: widget.dataUsage,
                  ),
                ),
                // los dispositivos que se manejan por la Wi-Fi: la PC y las televisiones (cada una con su consola)
                if (bridge != null)
                  ShellSection(
                    id: 'control',
                    label: 'Control',
                    glyph: HoloGlyph.control,
                    immersive: true,
                    builder: (context) => ControlSection(
                      pc: _controlController(bridge),
                      bridge: bridge,
                      tvs: _tvs,
                      cast: widget.screenCast,
                      tvDriverFactory: widget.tvDriverFactory,
                      waker: widget.tvWaker,
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}

/// Averigua quién es y qué rol tiene. Con sesión pregunta por el perfil (sin internet usa el rol de la última vez; si no hay ninguno,
/// lo dice y deja reintentar). **Sin sesión no bloquea nada**: usa la última cuenta que entró en este teléfono (o un perfil local si nunca
/// entró ninguna) para abrir sus datos locales. Cuando la sesión cambia no tira lo que hay abierto: solo actualiza el rol y el nombre.
class _RoleResolver extends StatefulWidget {
  const _RoleResolver({super.key, required this.account, required this.cache, required this.builder, required this.onSignOut});

  final AccountBackend account;
  final RoleCache cache;
  final Future<void> Function() onSignOut;

  /// `ownerId` es de quién son los datos locales que se abren (la cuenta con sesión, la última que entró, o `local`).
  /// `verified`: la cuenta ya canjeó su código (sin sesión o sin dato, `true`: no se bloquea nada).
  final Widget Function(BuildContext context, Role role, String? username, String ownerId, bool verified) builder;

  @override
  State<_RoleResolver> createState() => _RoleResolverState();
}

/// El dueño de los datos locales cuando nunca entró nadie en este teléfono.
const _localOwner = 'local';

class _RoleResolverState extends State<_RoleResolver> {
  Role? _role;
  String? _username;
  bool _verified = true;
  String? _ownerId;
  ChatException? _error;
  StreamSubscription<void>? _sub;
  bool _attached = false;
  int _token = 0;

  @override
  void initState() {
    super.initState();
    _sub = widget.account.authChanges.listen((_) => unawaited(_resolve()));
    unawaited(_resolve());
    _attached = true;
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }

  void _set(VoidCallback change) {
    if (_attached) {
      setState(change);
    } else {
      change(); // dentro de initState no hace falta (ni se puede) repintar
    }
  }

  Future<void> _resolve() async {
    final token = ++_token;
    final account = widget.account;
    final id = account.userId;
    if (id == null) {
      if (_role != null) return; // se perdió la sesión: sigue lo que había abierto
      final last = await widget.cache.readLast();
      if (!mounted || token != _token) return;
      _set(() {
        _role = last?.role ?? Role.intern;
        _ownerId = last?.userId ?? _localOwner;
        _verified = true;
        _error = null;
      });
      return;
    }
    if (_ownerId != id) {
      // otra cuenta (o la primera con sesión): no se hereda nada de la anterior
      _set(() {
        _role = null;
        _username = null;
        _verified = true;
        _ownerId = id;
        _error = null;
      });
    }
    try {
      final profile = await account.myProfile();
      final role = profile?.role ?? Role.intern;
      await widget.cache.write(id, role);
      if (!mounted || token != _token) return;
      _set(() {
        _username = profile?.username;
        _role = role;
        _verified = profile?.verified ?? true;
        _error = null;
      });
    } on ChatException catch (e) {
      final cached = await widget.cache.read(id);
      if (!mounted || token != _token) return;
      _set(() {
        if (cached != null) {
          _role = cached;
          _error = null;
        } else if (_role == null) {
          _error = e;
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final role = _role;
    final owner = _ownerId;
    if (role != null && owner != null) return widget.builder(context, role, _username, owner, _verified);
    final error = _error;
    if (error == null) return const Scaffold(body: Center(child: CircularProgressIndicator(strokeWidth: 2.4)));
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                error.message,
                key: const Key('role-error'),
                textAlign: TextAlign.center,
                style: TextStyle(color: context.colors.warn),
              ),
              const SizedBox(height: 8),
              TextButton(key: const Key('role-retry'), onPressed: () => unawaited(_resolve()), child: const Text('Reintentar')),
              TextButton(onPressed: widget.onSignOut, child: const Text('Cerrar sesión')),
            ],
          ),
        ),
      ),
    );
  }
}

/// El acceso del administrador (se abre desde Ajustes): correo y contraseña, con una X para cerrarla. Se cierra sola al entrar. Ya no
/// se puede crear una cuenta: las crea el administrador.
class _LoginRoute extends StatefulWidget {
  const _LoginRoute({required this.account});

  final AccountBackend account;

  @override
  State<_LoginRoute> createState() => _LoginRouteState();
}

class _LoginRouteState extends State<_LoginRoute> {
  StreamSubscription<void>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = widget.account.authChanges.listen((_) {
      if (!mounted || !widget.account.signedIn) return;
      final route = ModalRoute.of(context);
      if (route == null) return;
      // si hay otra pantalla encima, esa se cierra sola después: aquí solo se quita esta
      if (route.isCurrent) {
        Navigator.of(context).pop();
      } else {
        Navigator.of(context).removeRoute(route);
      }
    });
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final account = widget.account;
    return Stack(
      children: [
        LoginPage(onSignIn: account.signIn),
        SafeArea(
          child: Align(
            alignment: Alignment.topRight,
            child: IconButton(
              key: const Key('login-close'),
              tooltip: 'Cerrar',
              onPressed: () => Navigator.of(context).maybePop(),
              icon: Icon(Icons.close_rounded, color: context.colors.ink),
            ),
          ),
        ),
      ],
    );
  }
}

const _noSession = ChatException('Sin sesión: entra desde Configuración para sincronizar.', retryable: true, code: 'no_session');

class _GatedServer implements ServerBackend {
  _GatedServer(this._inner, this._account);

  final ServerBackend _inner;
  final AccountBackend _account;

  @override
  Future<ServerStats> serverStats() => _account.signedIn ? _inner.serverStats() : Future<ServerStats>.error(_noSession);
}

class _GatedCloud implements CloudBackend {
  _GatedCloud(this._inner, this._account);

  final CloudBackend _inner;
  final AccountBackend _account;

  @override
  Future<List<CloudFile>> listCloud() => _account.signedIn ? _inner.listCloud() : Future<List<CloudFile>>.error(_noSession);

  @override
  Future<String> cloudUrl(String path, {String? download}) => _account.signedIn ? _inner.cloudUrl(path, download: download) : Future<String>.error(_noSession);

  @override
  Future<CloudDeleteResult> deleteCloudFile(CloudFile file) => _account.signedIn ? _inner.deleteCloudFile(file) : Future<CloudDeleteResult>.error(_noSession);

  @override
  Future<String> uploadCloudFile(String name, String mime, Uint8List bytes) => _account.signedIn ? _inner.uploadCloudFile(name, mime, bytes) : Future<String>.error(_noSession);
}

/// Una tabla que se sincroniza (los eventos) habla con Supabase solo si hay sesión; sin ella avisa de que no hay conexión.
class _GatedRows<T extends SyncRow> implements RowBackend<T> {
  _GatedRows(this._inner, this._account);

  final RowBackend<T> _inner;
  final AccountBackend _account;

  @override
  Future<void> push(List<T> rows) => _account.signedIn ? _inner.push(rows) : Future<void>.error(_noSession);

  @override
  Future<List<T>> pull(String? since) => _account.signedIn ? _inner.pull(since) : Future<List<T>>.error(_noSession);
}

/// El almacén de las notas, que se abre aparte (leer las preferencias tarda): mientras tanto, cada llamada lo espera.
class _DeferredNoteStore implements NoteStore {
  _DeferredNoteStore(this._store);

  final Future<NoteStore> _store;

  @override
  Future<List<Note>> load() async => (await _store).load();

  @override
  Future<void> save(List<Note> notes) async => (await _store).save(notes);

  @override
  Future<List<Capsule>> loadCapsules() async => (await _store).loadCapsules();

  @override
  Future<void> saveCapsules(List<Capsule> capsules) async => (await _store).saveCapsules(capsules);
}

/// El almacén de los eventos, que se abre aparte (leer las preferencias tarda): mientras tanto, cada llamada lo espera.
class _DeferredEventStore implements RowStore<CalendarEvent> {
  _DeferredEventStore(this._store);

  final Future<EventStore> _store;

  @override
  Future<List<CalendarEvent>> load() async => (await _store).load();

  @override
  Future<void> save(List<CalendarEvent> rows) async => (await _store).save(rows);

  @override
  Future<String?> cursor() async => (await _store).cursor();

  @override
  Future<void> setCursor(String value) async => (await _store).setCursor(value);
}

/// La bóveda de contraseñas habla con Supabase solo si hay sesión; sin ella avisa de que no hay conexión (sin llamar a nadie).
class _GatedPasswords implements PasswordBackend {
  _GatedPasswords(this._inner, this._account);

  final PasswordBackend _inner;
  final AccountBackend _account;

  @override
  Future<VaultMeta?> loadMeta() => _account.signedIn ? _inner.loadMeta() : Future<VaultMeta?>.error(_noSession);

  @override
  Future<void> createMeta(VaultMeta meta) => _account.signedIn ? _inner.createMeta(meta) : Future<void>.error(_noSession);

  @override
  Future<List<VaultEntryRow>> loadRows() => _account.signedIn ? _inner.loadRows() : Future<List<VaultEntryRow>>.error(_noSession);

  @override
  Future<void> saveRow(VaultEntryRow row) => _account.signedIn ? _inner.saveRow(row) : Future<void>.error(_noSession);

  @override
  Future<void> deleteRow(String id, DateTime at) => _account.signedIn ? _inner.deleteRow(id, at) : Future<void>.error(_noSession);
}
