import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../data/account_backend.dart';
import '../data/admin_backend.dart';
import '../data/audio_engine.dart';
import '../data/audio_levels.dart';
import '../data/background_playback.dart';
import '../data/chat_backend.dart';
import '../data/cloud_files.dart';
import '../data/cover_store.dart';
import '../data/duration_cache.dart';
import '../data/favorites_store.dart';
import '../data/music_backend.dart';
import '../data/music_store.dart';
import '../data/gesture_settings.dart';
import '../data/local_notifier.dart';
import '../data/nav_hint_store.dart';
import '../data/server_stats.dart';
import '../models/profile.dart';
import '../state/cloud_controller.dart';
import '../state/dock_controller.dart';
import '../state/local_music_controller.dart';
import '../state/music_controller.dart';
import '../state/player_controller.dart';
import '../state/presence_beat.dart';
import '../state/users_controller.dart';
import '../state/server_controller.dart';
import '../state/now_playing_backdrop.dart';
import '../state/system_controller.dart';
import '../state/vault_controller.dart';
import '../state/wallpaper_controller.dart';
import '../state/weather_controller.dart';
import '../data/password_vault.dart';
import '../theme.dart';
import 'home_page.dart';
import 'login_page.dart';
import 'music_page.dart';
import 'nube_page.dart';
import 'passwords_page.dart';
import 'settings_page.dart';
import 'section_host.dart';
import 'widgets/app_section.dart';
import 'widgets/pixel_glyph.dart';

/// La puerta de entrada. Kyra es la app del administrador: sin una sesión de administrador verificado solo se ve el acceso. Si su sesión
/// caduca sola, lo abierto sigue (la música que ya suena, el Vault) y Configuración lo avisa. Con sesión se abren las secciones, que se
/// recorren con el menú circular (`SectionHost`): Inicio · Música. La **Nube** (en Configuración) junta lo del servidor (cuánto ocupa tu
/// Supabase y sus archivos), lo local (el Vault) y el chat con la PC. Con sesión también arranca la música: las canciones que lleguen se
/// guardan solas aunque estés en otra sección.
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
    this.notifier,
    this.background,
    this.weather,
    this.dock,
    this.system,
    this.vault,
    this.wallpaper,
    this.nowPlaying,
    this.navHint,
    this.gestures,
    this.now,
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

  /// El aviso del teléfono cuando el servidor se está llenando. Sin esto el aviso solo se ve dentro de la app.
  final LocalNotifier? notifier;

  /// Dónde se recuerda si los álbumes se ven en pila o en cuadrícula.


  /// Lo que mantiene la música sonando en segundo plano (red despierta, permiso de notificaciones) y el estado de la batería (Ajustes).
  final BackgroundPlayback? background;

  /// El clima de Inicio y su ciudad. Sin esto no hay tarjeta del clima ni ficha «Clima».
  final WeatherController? weather;


  /// Las 8 apps del disco de Inicio. Sin esto no hay disco ni grupo «Apps del disco».
  final DockController? dock;

  /// El estado del teléfono para Inicio (batería, memoria, almacenamiento y Wi-Fi). Sin esto esos paneles dicen que no hay.
  final SystemController? system;

  /// El Vault: una carpeta del almacenamiento para ver sus archivos e imágenes (la sección «Vault»). Sin esto la sección no sale.
  final VaultController? vault;

  /// El fondo de pantalla de Inicio. Sin esto no hay fondo ni grupo «Fondo de pantalla».
  final WallpaperController? wallpaper;

  /// La portada de lo que suena, para el fondo de toda la app: aquí se le da el reproductor. Sin esto el fondo no cambia al sonar.
  final NowPlayingBackdrop? nowPlaying;

  /// Si ya se enseñó cómo abrir el menú circular (la pista de Inicio). Sin esto no hay pista.
  final NavHintStore? navHint;

  /// Los ajustes de los gestos (tocar dos veces el fondo de Inicio para apagar la pantalla). Sin esto no hay ficha «Gestos» ni doble toque.
  final GestureSettings? gestures;

  /// El reloj de Inicio (en las pruebas, uno fijo).
  final DateTime Function()? now;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> with WidgetsBindingObserver {
  MusicController? _music;
  PlayerController? _player;
  LocalMusicController? _local;

  /// El álbum que Inicio pide abrir al entrar a Música (el botón del álbum del reproductor); `MusicPage` lo lee y lo vacía.
  final ValueNotifier<String?> _albumRequest = ValueNotifier(null);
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

  /// El latido de presencia: con sesión, cada 30 s le dice al servidor que sigues aquí.
  late final PresenceBeat? _presence = widget.admin == null ? null : PresenceBeat(widget.admin!);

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
    if (widget.account.signedIn) _presence?.start();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // al volver a la app se vuelve a medir el servidor (por si se llenó mientras tanto)
    if (state == AppLifecycleState.resumed && widget.account.signedIn) {
      unawaited(_server?.measure());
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

  /// Si ya se le dijo a Android si Kyra puede ser la pantalla de inicio (`null` = aún no).
  bool? _launcherAllowed;

  /// Kyra solo se ofrece como pantalla de inicio con la sesión del administrador. Solo se avisa a Android cuando eso cambia.
  void _allowLauncher(bool allowed) {
    if (_launcherAllowed == allowed) return;
    _launcherAllowed = allowed;
    unawaited(widget.dock?.allowLauncher(allowed));
  }

  /// Por qué esta cuenta no puede entrar, o `null` si puede: solo administradores verificados.
  String? _rejection(Role role, bool verified) {
    if (role != Role.admin) return 'Kyra es solo para cuentas de administrador.';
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
    return _server ??= ServerController(backend, widget.serverStore ?? MemoryServerStore(), notifier: widget.notifier)..start().ignore();
  }

  /// El panel «Usuarios» del administrador (quién está en línea, crear cuentas...). Sin la parte de administración no hay panel.
  UsersController? _usersController() {
    final backend = widget.admin;
    if (backend == null) return null;
    return _users ??= UsersController(backend);
  }

  CloudController? _cloudController() {
    final backend = _cloudGate;
    if (backend == null) return null;
    return _cloud ??= CloudController(backend);
  }

  MusicController _musicController() {
    final existing = _music;
    if (existing != null) return existing;
    final created = MusicController(widget.music, widget.musicStore, widget.saver);
    _music = created;
    created.start(remote: widget.account.signedIn); // sin sesión solo lo local
    return created;
  }

  PlayerController _playerController(LocalMusicController local) {
    final existing = _player;
    if (existing != null) return existing;
    final created = PlayerController(widget.music, widget.engine(), durations: _durations, art: local, levels: widget.levels, hooks: widget.background);
    _player = created;
    widget.nowPlaying?.attach(created);
    return created;
  }

  LocalMusicController _localController(MusicController music) =>
      _local ??= LocalMusicController(music, widget.saver, durations: _durations, covers: widget.covers)..refresh();

  void _stopMusic() {
    widget.nowPlaying?.attach(null);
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
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_authSub?.cancel());
    _expired.dispose();
    _accessNotice.dispose();
    _presence?.stop();
    _albumRequest.dispose();
    _stopMusic();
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
            // Las secciones, en el orden del menú circular. Se abre en Inicio; Configuración es una opción más del menú (abre su hoja).
            Widget settingsPage({String? tile}) => SettingsPage(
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
              wallpaper: widget.wallpaper,
              server: server,
              users: _usersController(),
              vault: widget.vault,
              gestures: widget.gestures,
              system: widget.system,
              initialTile: tile,
              // las secciones que son una pantalla entera viven en Configuración (no en el menú circular): su ficha las abre encima
              links: [
                SettingsLink(
                    id: 'nube',
                    title: 'Nube',
                    icon: Icons.cloud_outlined,
                    builder: (context) => NubePage(
                      account: account,
                      admin: true,
                      server: server,
                      cloud: cloud,
                      vault: widget.vault,
                      chat: widget.chat,
                      player: player,
                      // desde aquí, la carpeta del Vault se elige volviendo a Configuración
                      onOpenSettings: () => unawaited(Navigator.of(context).maybePop()),
                      onSignIn: () => _openLogin(context),
                      now: widget.now,
                    ),
                  ),
                if (_passwordsGate != null)
                  SettingsLink(id: 'passwords', title: 'Contraseñas', icon: Icons.lock_outline_rounded, builder: (_) => PasswordsPage(backend: _passwordsGate)),
              ],
            );
            return SectionHost(
              key: ValueKey('home-$ownerId'),
              initial: 0,
              canExit: () => !(widget.dock?.isLauncher ?? false),
              dock: widget.dock,
              hint: widget.navHint,
              actions: [
                NavAction(
                  id: 'settings',
                  icon: Icons.settings_outlined,
                  glyph: PixelGlyphs.settings,
                  label: 'Configuración',
                  run: (context) => unawaited(showSettings(context, settingsPage())),
                ),
                // los atajos (solo en el mosaico de CyberKyora): las fichas de Configuración y el Wi-Fi
                if (widget.wallpaper != null)
                  NavAction(
                    id: 'cfg-wallpaper',
                    icon: Icons.wallpaper_outlined,
                    label: 'Fondo',
                    small: true,
                    shortcut: true,
                    run: (context) => unawaited(showSettings(context, settingsPage(tile: 'wallpaper'))),
                  ),
                NavAction(
                  id: 'cfg-account',
                  icon: Icons.person_outline_rounded,
                  label: 'Cuenta',
                  small: true,
                  shortcut: true,
                  run: (context) => unawaited(showSettings(context, settingsPage(tile: 'account'))),
                ),
                if (widget.system != null) ...[
                  NavAction(
                    id: 'quick-wifi',
                    icon: Icons.wifi_rounded,
                    label: 'Wi-Fi',
                    small: true,
                    shortcut: true,
                    run: (_) => unawaited(widget.system!.openWifi()),
                  ),
                ],
              ],
              sections: [
                AppSection(
                  id: 'home',
                  icon: Icons.home_outlined,
                  glyph: PixelGlyphs.home,
                  label: 'Inicio',
                  builder: (context) => HomePage(
                    onOpenSettings: () => unawaited(showSettings(context, settingsPage(tile: 'weather'))),
                    weather: widget.weather,
                    dock: widget.dock,
                    system: widget.system,
                    gestures: widget.gestures,
                    player: player,
                    favorites: widget.favorites,
                    albumRequest: _albumRequest,
                    albumOf: local.albumIdOf,
                    now: widget.now,
                  ),
                ),
                AppSection(
                  id: 'music',
                  icon: Icons.music_note_outlined,
                  glyph: PixelGlyphs.music,
                  label: 'Música',
                  builder: (_) => MusicPage(controller: music, player: player, local: local, favorites: widget.favorites, openAlbum: _albumRequest),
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
  Future<void> uploadCloudFile(String name, String mime, Uint8List bytes) => _account.signedIn ? _inner.uploadCloudFile(name, mime, bytes) : Future<void>.error(_noSession);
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
