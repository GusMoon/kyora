import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_divisions_store.dart';
import '../data/gesture_settings.dart';
import '../data/speaker.dart';
import '../data/speech_input.dart';
import '../state/app_divisions_controller.dart';
import '../state/dock_controller.dart';
import '../state/player_controller.dart';
import '../state/server_controller.dart';
import '../state/system_controller.dart';
import '../state/weather_controller.dart';
import '../theme.dart';
import '../util/format.dart';
import '../voice/voice_assistant.dart';
import '../data/installed_apps.dart';
import 'apps/app_grid.dart';
import 'apps/icon_picker.dart';
import 'holo/holo.dart';
import 'holo/app_icon_view.dart';
import 'holo/holo_icons.dart';
import 'holo/holo_menu.dart';
import 'holo/holo_panel.dart';
import 'home/holo_tree.dart';
import 'home/section_badge.dart';
import 'music/top_bar_player.dart';
import 'status/status_panel.dart';
import 'voice/voice_button.dart';
import 'widgets/double_tap_listener.dart';
import 'widgets/quick_apps.dart';

/// Una sección de Mobile (Calendar, Music, Server, Chat, Config): su ficha en el inicio y lo que se ve al abrirla.
class ShellSection {
  const ShellSection({required this.id, required this.label, required this.glyph, required this.builder});

  final String id;
  final String label;
  final HoloGlyph glyph;
  final WidgetBuilder builder;
}

/// El contenedor de toda la app (en horizontal), por capas:
///
/// 1. El fondo del holograma (lo pinta `AppBackdrop`).
/// 2. La **barra de arriba**: «KYORA ECOSYSTEM» (tocarlo vuelve al inicio), la hora, la sección abierta, lo que suena (fuera de Music) y
///    los iconos del teléfono.
/// 3. El **inicio** (el estado del teléfono, el árbol y las fichas de las secciones) o la **sección abierta**, en su propio navegador (lo que
///    una sección abre encima se queda dentro de la pantalla). El inicio no se destruye nunca y la última sección que se dejó se guarda
///    viva escondida: volver a ellas es inmediato.
/// 4. Lo que se abre encima con los gestos: la **cuadrícula de apps** (deslizar hacia arriba) y el **panel de estado** (deslizar a la izquierda).
/// 5. La **barra de las 6 apps**, centrada abajo, **siempre visible** (en todas las secciones y encima de todo).
/// 6. Dos **botones invisibles** en las esquinas de abajo: el de la izquierda retrocede (lo mismo que «atrás», salvo que en el inicio no
///    cierra la app) y el de la derecha **regresa** a la sección de la que acabas de retroceder.
///
/// Los gestos compiten con lo que se desplaza: dentro de una lista o un carrusel gana la lista; en lo que no se desplaza (la barra de apps,
/// la barra de arriba, los fondos) gana el gesto. «Atrás» cierra primero lo de encima, luego lo abierto dentro de la sección, luego vuelve al
/// inicio y, desde el inicio, cierra la app (salvo que Mobile sea la pantalla de inicio del teléfono).
class MobileShell extends StatefulWidget {
  const MobileShell({
    super.key,
    required this.sections,
    this.dock,
    this.divisions,
    this.player,
    this.system,
    this.weather,
    this.server,
    this.gestures,
    this.requests,
    this.canExit,
    this.now,
    this.musicId = 'music',
    this.voice,
    this.speech,
    this.speaker,
  });

  final List<ShellSection> sections;
  final DockController? dock;
  final AppDivisionsController? divisions;
  final PlayerController? player;
  final SystemController? system;
  final WeatherController? weather;
  final ServerController? server;

  /// Los ajustes de los gestos (tocar dos veces el inicio apaga la pantalla). Sin esto, encendido.
  final GestureSettings? gestures;

  /// Peticiones de abrir una sección por su `id` desde fuera (tocar una notificación de Claude abre «chat»).
  final Stream<String>? requests;

  /// Si «atrás» en el inicio puede cerrar la app. Sin esto, sí.
  final bool Function()? canExit;

  /// El reloj de la barra de arriba (en las pruebas, uno fijo).
  final DateTime Function()? now;

  /// La sección de la música: fuera de ella, lo que suena sale en la barra de arriba.
  final String musicId;

  /// Los comandos de voz (el micrófono de la barra de arriba): el asistente, el reconocimiento y la voz que contesta. Sin los dos primeros
  /// no hay micrófono.
  final VoiceAssistant? voice;
  final SpeechInput? speech;
  final Speaker? speaker;

  static const screenKey = Key('device-screen');

  /// Abre la sección con ese `id` (o el inicio con `null`) desde cualquier pantalla de dentro.
  static void goTo(BuildContext context, String? id) => context.findAncestorStateOfType<_MobileShellState>()?._open(id);

  /// La sección abierta (`null` = el inicio), o `null` si no hay un `MobileShell` encima.
  static String? currentOf(BuildContext context) => context.findAncestorStateOfType<_MobileShellState>()?._current;

  @override
  State<MobileShell> createState() => _MobileShellState();
}

enum _Overlay { none, apps, status }

class _MobileShellState extends State<MobileShell> with WidgetsBindingObserver {
  String? _current;

  /// La última sección que se dejó: se guarda viva (escondida) para volver a ella sin esperar. Solo una: la anterior se destruye.
  String? _kept;
  _Overlay _overlay = _Overlay.none;
  final Map<String, GlobalKey<NavigatorState>> _navigators = {};
  StreamSubscription<String>? _requests;
  Timer? _clock;
  late final ValueNotifier<DateTime> _time = ValueNotifier(widget.now?.call() ?? DateTime.now());

  /// Las secciones de las que se retrocedió (la última, arriba): el botón de la derecha regresa a ellas. Abrir otra sección por tu cuenta
  /// las olvida.
  final List<String> _forward = [];

  // lo que lleva recorrido el dedo en el gesto actual
  double _dx = 0, _dy = 0;

  /// Cuánto hay que deslizar (o con qué velocidad) para que cuente como gesto.
  static const swipeDistance = 80.0;
  static const swipeVelocity = 450.0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _requests = widget.requests?.listen(_open);
    widget.system?.watch();
    final dock = widget.dock;
    if (dock != null && !dock.loaded) unawaited(dock.refresh());
    // la hora de la barra de arriba, al cambiar el minuto
    _clock = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) _time.value = widget.now?.call() ?? DateTime.now();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(widget.dock?.refresh()); // pudo instalarse o quitarse alguna app
      unawaited(widget.system?.refresh());
      _hideSystemBars(); // Android suelta el modo inmersivo al volver de otra app
    }
  }

  double _keyboard = 0;

  @override
  void didChangeMetrics() {
    // al cerrarse el teclado, Android vuelve a enseñar sus barras: se esconden otra vez
    final view = WidgetsBinding.instance.platformDispatcher.views.firstOrNull;
    final now = view == null ? 0.0 : view.viewInsets.bottom;
    if (_keyboard > 0 && now == 0) _hideSystemBars();
    _keyboard = now;
  }

  /// La barra de estado y la de gestos de Android, escondidas: salen unos segundos al deslizar desde el borde (modo inmersivo «pegajoso»).
  void _hideSystemBars() => unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky));

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_requests?.cancel());
    widget.system?.unwatch();
    _clock?.cancel();
    _time.dispose();
    super.dispose();
  }

  ShellSection? _section(String? id) => id == null ? null : widget.sections.where((s) => s.id == id).firstOrNull;

  void _open(String? id, {bool keepForward = false}) {
    if (!mounted) return;
    if (id != null && _section(id) == null) return;
    setState(() {
      if (!keepForward) _forward.clear();
      _overlay = _Overlay.none;
      final leaving = _current;
      if (leaving != id) {
        if (leaving != null) {
          _kept = leaving;
        } else if (_kept == id) {
          _kept = null;
        }
      }
      _current = id;
      // solo siguen vivas la abierta y la guardada
      _navigators.removeWhere((key, _) => key != _current && key != _kept);
    });
  }

  /// Dos toques en el inicio: apaga la pantalla (con el servicio de accesibilidad de Kyora). Si no está activado, lo avisa con un botón
  /// para activarlo.
  Future<void> _lockScreen() async {
    final system = widget.system;
    if (system == null || !(widget.gestures?.doubleTapOff ?? true)) return;
    if (await system.lockScreen() || !mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('Para apagar la pantalla con dos toques, activa «Kyora» en Ajustes > Accesibilidad.'),
          duration: const Duration(seconds: 5),
          action: SnackBarAction(label: 'Abrir', onPressed: () => unawaited(system.openLockSettings())),
        ),
      );
  }

  void _setOverlay(_Overlay next) {
    if (_overlay == next) return;
    if (next != _Overlay.none) unawaited(HapticFeedback.lightImpact());
    setState(() => _overlay = next);
  }

  /// «Atrás»: lo de encima, lo abierto en la sección, el inicio y, por último, salir (`exit: false`: en el inicio no hace nada).
  Future<void> _back({bool exit = true}) async {
    if (_overlay != _Overlay.none) return _setOverlay(_Overlay.none);
    final nav = _current == null ? null : _navigators[_current]?.currentState;
    if (nav != null && await nav.maybePop()) return;
    final leaving = _current;
    if (leaving != null) {
      _open(null, keepForward: true);
      if (mounted) setState(() => _forward.add(leaving));
      return;
    }
    if (exit && (widget.canExit?.call() ?? true)) await SystemNavigator.pop();
  }

  /// «Regresar»: vuelve a la sección de la que se retrocedió (si no hay ninguna, no hace nada).
  void _goForward() {
    if (_forward.isEmpty) return;
    final id = _forward.last;
    _forward.removeLast();
    _open(id, keepForward: true);
  }

  void _onVerticalEnd(DragEndDetails details) {
    final v = details.primaryVelocity ?? 0;
    final up = _dy < -swipeDistance || (v < -swipeVelocity && _dy < -24);
    final down = _dy > swipeDistance || (v > swipeVelocity && _dy > 24);
    if (up && _overlay == _Overlay.none && widget.dock != null) _setOverlay(_Overlay.apps);
    if (down && _overlay == _Overlay.apps) _setOverlay(_Overlay.none);
  }

  void _onHorizontalEnd(DragEndDetails details) {
    final v = details.primaryVelocity ?? 0;
    final left = _dx < -swipeDistance || (v < -swipeVelocity && _dx < -24);
    final right = _dx > swipeDistance || (v > swipeVelocity && _dx > 24);
    if (left && _overlay == _Overlay.none) _setOverlay(_Overlay.status);
    if (right && _overlay == _Overlay.status) _setOverlay(_Overlay.none);
  }

  @override
  Widget build(BuildContext context) {
    final section = _section(_current);
    // con el teclado abierto (escribir un prompt) se quitan las barras de la app y la sección llega hasta el teclado
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final typing = keyboard > 0;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_back());
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        resizeToAvoidBottomInset: false,
        body: GestureDetector(
          key: MobileShell.screenKey,
          behavior: HitTestBehavior.translucent,
          onVerticalDragStart: (_) => _dy = 0,
          onVerticalDragUpdate: (d) => _dy += d.delta.dy,
          onVerticalDragEnd: _onVerticalEnd,
          onHorizontalDragStart: (_) => _dx = 0,
          onHorizontalDragUpdate: (d) => _dx += d.delta.dx,
          onHorizontalDragEnd: _onHorizontalEnd,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // 2. la barra de arriba
              AnimatedPositioned(
                duration: Holo.fast,
                curve: Curves.easeOutCubic,
                left: 0,
                right: 0,
                top: typing ? -Holo.topBarHeight : 0,
                height: Holo.topBarHeight,
                child: ValueListenableBuilder<DateTime>(
                  valueListenable: _time,
                  builder: (context, now, _) => _TopBar(
                    section: section,
                    now: now,
                    system: widget.system,
                    player: _current == widget.musicId ? null : widget.player,
                    onHome: () => _open(null),
                    onMusic: () => _open(widget.musicId),
                    voice: widget.voice == null || widget.speech == null
                        ? null
                        : VoiceButton(
                            assistant: widget.voice!,
                            speech: widget.speech!,
                            speaker: widget.speaker,
                            sections: {for (final s in widget.sections) s.id: s.label},
                            onSection: _open,
                          ),
                  ),
                ),
              ),
              // 3. el inicio o la sección
              AnimatedPositioned(
                duration: Holo.fast,
                curve: Curves.easeOutCubic,
                left: 0,
                right: 0,
                top: typing ? 0 : Holo.topBarHeight,
                bottom: typing ? keyboard : Holo.dockHeight,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // el inicio no se destruye: escondido no se pinta ni gira
                    _Pane(
                      key: const ValueKey('home'),
                      visible: section == null,
                      child: _Home(
                        sections: widget.sections,
                        system: widget.system,
                        weather: widget.weather,
                        server: widget.server,
                        gestures: widget.gestures,
                        onOpen: _open,
                        onDoubleTap: () => unawaited(_lockScreen()),
                      ),
                    ),
                    for (final id in [?_kept, ?_current])
                      if (_section(id) case final alive?)
                        _Pane(
                          key: ValueKey('section-$id'),
                          visible: id == _current,
                          child: _SectionNavigator(navigatorKey: _navigators.putIfAbsent(id, GlobalKey<NavigatorState>.new), section: alive),
                        ),
                  ],
                ),
              ),
              // 4. lo de encima: el velo (tocarlo cierra), la cuadrícula de apps y el panel de estado
              IgnorePointer(
                ignoring: _overlay == _Overlay.none,
                child: AnimatedOpacity(
                  duration: Holo.fast,
                  opacity: _overlay == _Overlay.none ? 0 : 1,
                  child: GestureDetector(
                    key: const Key('overlay-scrim'),
                    onTap: () => _setOverlay(_Overlay.none),
                    child: ColoredBox(color: Colors.black.withValues(alpha: _overlay == _Overlay.apps ? 0.72 : 0.4)),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: Holo.topBarHeight,
                bottom: Holo.dockHeight,
                child: IgnorePointer(
                  ignoring: _overlay != _Overlay.apps,
                  child: AnimatedSlide(
                    duration: Holo.medium,
                    curve: Curves.easeOutCubic,
                    offset: _overlay == _Overlay.apps ? Offset.zero : const Offset(0, 0.08),
                    child: AnimatedOpacity(
                      duration: Holo.medium,
                      opacity: _overlay == _Overlay.apps ? 1 : 0,
                      child: _overlay == _Overlay.apps && widget.dock != null
                          ? AppGrid(
                              dock: widget.dock!,
                              divisions: widget.divisions ?? _fallbackDivisions,
                              onClose: () => _setOverlay(_Overlay.none),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ),
                ),
              ),
              Positioned(
                right: 16,
                top: Holo.topBarHeight + 4,
                bottom: Holo.dockHeight + 6,
                width: StatusPanel.width,
                child: IgnorePointer(
                  ignoring: _overlay != _Overlay.status,
                  child: AnimatedSlide(
                    duration: Holo.medium,
                    curve: Curves.easeOutCubic,
                    offset: _overlay == _Overlay.status ? Offset.zero : const Offset(1.1, 0),
                    child: _overlay == _Overlay.status
                        ? StatusPanel(system: widget.system, weather: widget.weather, server: widget.server, onClose: () => _setOverlay(_Overlay.none))
                        : const SizedBox.shrink(),
                  ),
                ),
              ),
              // 5. la barra de las 6 apps: siempre
              if (widget.dock != null)
                AnimatedPositioned(
                  duration: Holo.fast,
                  curve: Curves.easeOutCubic,
                  left: 0,
                  right: 0,
                  bottom: typing ? -Holo.dockHeight : 0,
                  height: Holo.dockHeight,
                  child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: AppDock(dock: widget.dock!))),
                ),
              // 6. los botones invisibles de las esquinas de abajo: retroceder (izquierda) y regresar (derecha)
              if (!typing) ...[
                Positioned(
                  left: 0,
                  bottom: 0,
                  width: cornerWidth,
                  height: cornerHeight,
                  child: Semantics(
                    button: true,
                    label: 'Retroceder',
                    child: GestureDetector(key: const Key('corner-back'), behavior: HitTestBehavior.opaque, onTap: () => unawaited(_back(exit: false))),
                  ),
                ),
                Positioned(
                  right: 0,
                  bottom: 0,
                  width: cornerWidth,
                  height: cornerHeight,
                  child: Semantics(
                    button: true,
                    label: 'Regresar',
                    child: GestureDetector(key: const Key('corner-forward'), behavior: HitTestBehavior.opaque, onTap: _goForward),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// El ancho y el alto de cada botón invisible de las esquinas: toda la esquina de la barra de abajo y un poco más arriba y adentro.
  static const cornerWidth = 88.0;
  static const cornerHeight = Holo.dockHeight + 10;

  /// Sin controlador de divisiones (solo en pruebas): uno en memoria.
  late final AppDivisionsController _fallbackDivisions = AppDivisionsController(MemoryAppDivisionsStore());
}

/// Una pantalla del contenedor (el inicio o una sección): escondida no se pinta, no recibe toques y sus animaciones se paran; al volver a
/// verse aparece con un fundido corto (120 ms).
class _Pane extends StatefulWidget {
  const _Pane({super.key, required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  State<_Pane> createState() => _PaneState();
}

class _PaneState extends State<_Pane> with SingleTickerProviderStateMixin {
  late final AnimationController _fade = AnimationController(vsync: this, duration: Holo.fast, value: widget.visible ? 0 : 1);

  @override
  void initState() {
    super.initState();
    if (widget.visible) unawaited(_fade.forward());
  }

  @override
  void didUpdateWidget(covariant _Pane old) {
    super.didUpdateWidget(old);
    if (widget.visible && !old.visible) unawaited(_fade.forward(from: 0));
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Offstage(
    offstage: !widget.visible,
    child: TickerMode(
      enabled: widget.visible,
      child: FadeTransition(opacity: _fade, child: RepaintBoundary(child: widget.child)),
    ),
  );
}

/// La sección abierta, en su propio navegador.
class _SectionNavigator extends StatelessWidget {
  const _SectionNavigator({required this.navigatorKey, required this.section});

  final GlobalKey<NavigatorState> navigatorKey;
  final ShellSection section;

  @override
  Widget build(BuildContext context) => Navigator(
    key: navigatorKey,
    onGenerateRoute: (settings) => PageRouteBuilder<void>(
      settings: settings,
      transitionDuration: Duration.zero,
      pageBuilder: (context, _, _) => section.builder(context),
    ),
  );
}

/// La barra de arriba: la marca con su trazo, la hora, la sección abierta, lo que suena y los iconos del teléfono.
class _TopBar extends StatelessWidget {
  const _TopBar({required this.section, required this.now, required this.system, required this.player, required this.onHome, required this.onMusic, this.voice});

  final ShellSection? section;
  final DateTime now;
  final SystemController? system;

  /// Lo que suena (`null` en Music: ahí ya se ve).
  final PlayerController? player;
  final VoidCallback onHome;
  final VoidCallback onMusic;

  /// El micrófono de los comandos de voz.
  final Widget? voice;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 6, 20, 0),
      child: Row(
        children: [
          // en una pantalla estrecha (no debería: Mobile va en horizontal) se encoge en vez de salirse
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GestureDetector(
                    key: const Key('brand'),
                    behavior: HitTestBehavior.opaque,
                    onTap: onHome,
                    child: const BrandMark(),
                  ),
                  const SizedBox(width: 22),
                  Text(clockText(now), key: const Key('top-clock'), style: Holo.mono(size: 14, color: c.ink)),
                  if (section != null) ...[
                    const SizedBox(width: 18),
                    Text('/', style: Holo.label(size: 14, color: c.accent)),
                    const SizedBox(width: 10),
                    Text(section!.label.toUpperCase(), key: const Key('top-section'), style: Holo.label(size: 13, color: c.ink)),
                  ],
                ],
              ),
            ),
          ),
          if (player != null) ...[TopBarPlayer(player: player!, onOpen: onMusic), const SizedBox(width: 14)],
          if (voice != null) ...[voice!, const SizedBox(width: 12)],
          if (system != null) ListenableBuilder(listenable: system!, builder: (context, _) => StatusIcons(stats: system!.stats)),
        ],
      ),
    );
  }
}

/// «KYORA ECOSYSTEM» inclinado, con el trazo que lo subraya y termina en una barra diagonal (como la marca de la referencia).
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 15});

  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Transform(
      transform: Matrix4.skewX(-0.22),
      alignment: Alignment.bottomLeft,
      child: CustomPaint(
        foregroundPainter: _SwooshPainter(c.accent),
        child: Padding(
          padding: EdgeInsets.only(bottom: size * 0.45, right: size * 1.4),
          child: Text('KYORA ECOSYSTEM', style: Holo.label(size: size, color: c.ink, weight: 800, spacing: 1.6)),
        ),
      ),
    );
  }
}

class _SwooshPainter extends CustomPainter {
  _SwooshPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height - 2;
    final glow = Paint()
      ..color = color.withValues(alpha: 0.22)
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    final line = Paint()
      ..color = color
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    final path = Path()
      ..moveTo(0, y)
      ..lineTo(size.width - 14, y)
      ..lineTo(size.width - 2, y - size.height * 0.75);
    canvas.drawPath(path, glow..style = PaintingStyle.stroke);
    canvas.drawPath(path, line..style = PaintingStyle.stroke);
  }

  @override
  bool shouldRepaint(covariant _SwooshPainter old) => old.color != color;
}

/// El inicio, de izquierda a derecha: **el panel de estado** en pequeño, pegado a la esquina, **el árbol** girando sobre su suelo de holograma y **las
/// fichas de las secciones** en filas de 3. En una pantalla estrecha (no debería: Mobile va en horizontal) solo salen las fichas. Tocar dos
/// veces el inicio (fuera del estado y de las fichas) apaga la pantalla.
class _Home extends StatefulWidget {
  const _Home({required this.sections, required this.onOpen, required this.onDoubleTap, this.system, this.weather, this.server, this.gestures});

  final List<ShellSection> sections;
  final ValueChanged<String> onOpen;
  final VoidCallback onDoubleTap;
  final SystemController? system;
  final WeatherController? weather;
  final ServerController? server;
  final GestureSettings? gestures;

  static const perRow = 3;
  static const gap = 10.0;

  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  final _info = GlobalKey();
  final _badges = GlobalKey();

  /// Si un punto de la pantalla cae sobre lo que tiene `key`.
  static bool _over(GlobalKey key, Offset global) {
    final box = key.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return false;
    return (Offset.zero & box.size).contains(box.globalToLocal(global));
  }

  void _onDoubleTap(Offset at) {
    if (_over(_info, at) || _over(_badges, at)) return;
    unawaited(HapticFeedback.mediumImpact());
    widget.onDoubleTap();
  }

  @override
  Widget build(BuildContext context) {
    final sections = widget.sections;
    return ListenableBuilder(
      listenable: Listenable.merge([?widget.gestures]),
      builder: (context, _) => DoubleTapListener(
        enabled: (widget.gestures?.doubleTapOff ?? true) && widget.system != null,
        onDoubleTap: _onDoubleTap,
        child: LayoutBuilder(
          builder: (context, box) {
            final rows = (sections.length / _Home.perRow).ceil().clamp(1, 99);
            final height = ((box.maxHeight - 16 - _Home.gap * (rows - 1)) / rows).clamp(80.0, 124.0).toDouble();
            final width = (height * 0.78).clamp(70.0, 96.0).toDouble();
            final grid = Column(
              key: _badges,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var r = 0; r < rows; r++) ...[
                  if (r > 0) const SizedBox(height: _Home.gap),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = r * _Home.perRow; i < math.min((r + 1) * _Home.perRow, sections.length); i++) ...[
                        if (i > r * _Home.perRow) const SizedBox(width: _Home.gap),
                        SectionBadge(
                          key: Key('card-${sections[i].id}'),
                          glyph: sections[i].glyph,
                          label: sections[i].label,
                          width: width,
                          height: height,
                          onTap: () => widget.onOpen(sections[i].id),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            );
            final wide = box.maxWidth >= 600 && box.maxWidth > box.maxHeight;
            if (!wide) return Center(child: FittedBox(fit: BoxFit.scaleDown, child: grid));
            return Padding(
              padding: const EdgeInsets.fromLTRB(10, 2, 22, 6),
              child: Row(
                children: [
                  SizedBox(
                    key: _info,
                    width: StatusPanel.compactWidth,
                    child: StatusPanel(compact: true, system: widget.system, weather: widget.weather, server: widget.server),
                  ),
                  const Expanded(child: HomeTree(key: Key('home-tree-view'))),
                  FittedBox(fit: BoxFit.scaleDown, child: grid),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// La barra de las 6 apps: cada icono suelto (sin ficha ni reflejo), translúcido y con su brillo de neón. Tocar abre la app; mantener cambia la app de ese lugar. Un lugar vacío
/// lleva un `+`.
class AppDock extends StatelessWidget {
  const AppDock({super.key, required this.dock});

  final DockController dock;

  static const slotWidth = 68.0;
  static const iconSize = 54.0;

  /// Mantener un lugar de la barra: con una app puesta, cambiarla, cambiarle el icono o dejarlo vacío; vacío, elegir una app.
  Future<void> _slotMenu(BuildContext context, int slot, InstalledApp? app) async {
    final icons = AppIconsScope.maybeOf(context);
    if (app == null) return showQuickAppPicker(context, dock, slot);
    final choice = await showHoloMenu<String>(
      context,
      title: app.label,
      items: [
        const HoloMenuItem(value: 'app', label: 'Cambiar de app…', glyph: HoloGlyph.apps),
        if (icons != null) const HoloMenuItem(value: 'icon', label: 'Cambiar icono…', glyph: HoloGlyph.image),
        const HoloMenuItem(value: 'clear', label: 'Dejar el lugar vacío', glyph: HoloGlyph.close, danger: true),
      ],
    );
    if (!context.mounted) return;
    switch (choice) {
      case 'app':
        await showQuickAppPicker(context, dock, slot);
      case 'icon':
        if (icons != null) await showIconPicker(context, app: app, icons: icons);
      case 'clear':
        await dock.clearSlot(slot);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListenableBuilder(
      listenable: dock,
      builder: (context, _) {
        final slots = dock.slots;
        return SizedBox(
          key: const Key('app-dock'),
          width: slotWidth * slots.length + 40,
          child: Stack(
            alignment: Alignment.bottomCenter,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < slots.length; i++)
                    SizedBox(
                      width: slotWidth,
                      height: Holo.dockHeight,
                      child: HoloTap(
                        key: Key('dock-$i'),
                        onTap: slots[i] == null ? () => unawaited(showQuickAppPicker(context, dock, i)) : () async {
                          final ok = await dock.open(i);
                          if (!ok && context.mounted) unawaited(HapticFeedback.heavyImpact());
                        },
                        onLongPress: () => unawaited(_slotMenu(context, i, slots[i])),
                        builder: (context, pressed) => Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Align(
                            alignment: Alignment.topCenter,
                            child: slots[i] == null
                                ? SizedBox.square(dimension: iconSize, child: Center(child: HoloIcon(HoloGlyph.plus, size: 24, color: c.dim, glow: false)))
                                : Opacity(
                                    opacity: pressed ? 0.55 : 1,
                                    child: AppIconView(package: slots[i]!.package, label: slots[i]!.label, bytes: slots[i]!.icon, size: iconSize, boxed: false),
                                  ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
