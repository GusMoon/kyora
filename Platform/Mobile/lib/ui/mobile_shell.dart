import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_divisions_store.dart';
import '../data/gesture_settings.dart';
import '../data/speaker.dart';
import '../data/speech_input.dart';
import '../state/app_divisions_controller.dart';
import '../state/data_usage_controller.dart';
import '../state/dock_controller.dart';
import '../state/player_controller.dart';
import '../state/server_controller.dart';
import '../state/system_controller.dart';
import '../state/weather_controller.dart';
import '../theme.dart';
import '../util/format.dart';
import '../voice/voice_assistant.dart';
import 'apps/app_grid.dart';
import 'holo/holo.dart';
import 'holo/holo_background.dart';
import 'holo/app_icon_view.dart';
import 'holo/holo_icons.dart';
import 'holo/holo_panel.dart';
import 'home/section_badge.dart';
import 'keyboard/kyora_keyboard.dart';
import 'music/top_bar_player.dart';
import 'notices/notice_layer.dart';
import 'status/reactor_panel.dart';
import 'status/status_icons.dart';
import 'voice/voice_button.dart';
import 'widgets/double_tap_listener.dart';
import 'widgets/edge_motion.dart';
import 'widgets/hack_text.dart';
import 'widgets/quick_apps.dart';

/// Una función de Mobile (Calendar, Notes, Music, Archivos, Servidor, Chat, Config, Control): su ficha en el inicio y lo que se ve al abrirla.
class ShellSection {
  const ShellSection({required this.id, required this.label, required this.glyph, this.builder, this.shown, this.watch, this.immersive = false});

  final String id;
  final String label;
  final HoloGlyph glyph;

  /// Lo que se ve al abrirla. Sin esto, su ficha está pero tocarla no abre nada (todavía).
  final WidgetBuilder? builder;

  /// Si su ficha sale ahora en el inicio (sin esto, siempre); [watch] avisa cuando puede cambiar (la ficha Control solo sale con la PC
  /// encendida).
  final bool Function()? shown;
  final Listenable? watch;

  /// Ocupa toda la pantalla salvo la barra de abajo: mientras está abierta la barra de arriba se esconde (el Control).
  final bool immersive;

  bool get visible => shown?.call() ?? true;
}

/// El contenedor de toda la app (en horizontal), por capas:
///
/// 1. El fondo del holograma (lo pinta `AppBackdrop`).
/// 2. La **barra de arriba**: «KYORA ECOSYSTEM» (tocarlo vuelve al inicio), la hora, la sección abierta, lo que suena (fuera de Music) y
///    los iconos del teléfono.
/// 3. El **inicio** (las fichas de las funciones) o la **sección abierta**, en su propio navegador (lo que una sección abre encima se queda
///    dentro de la pantalla). El inicio no se destruye nunca y la última sección que se dejó se guarda viva escondida: volver a ellas es
///    inmediato. Al cambiar de una a otra, los componentes de la que se va **se van hacia sus bordes** y los de la que llega vienen desde
///    los suyos; los textos se descifran y los modelos se proyectan como un holograma (ver `PaneMotion`).
/// 4. Lo que se abre encima: la **cuadrícula de apps** (deslizar hacia arriba) y la **lista de avisos** (la campana de la barra de arriba).
/// 5. La **barra de las 6 apps**, centrada y pegada al borde de abajo sobre su base de luz, con su reflejo, **siempre visible**.
/// 6. Dos **botones invisibles** en las esquinas de abajo: el de la izquierda retrocede (lo mismo que «atrás», salvo que en el inicio no
///    cierra la app) y el de la derecha **regresa** a la sección de la que acabas de retroceder.
/// 7. La **barra de abajo** entera (iconos y esquinas): mantener el dedo un momento abre el **reactor** (brillo, volumen, conexiones y todo
///    el estado del teléfono), encima de todo.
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
    this.dataUsage,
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

  /// Uso de datos (el reactor dice si hay algo en pausa por los datos móviles).
  final DataUsageController? dataUsage;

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

enum _Overlay { none, apps, notices, reactor }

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
  double _dy = 0;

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
      if (_overlay == _Overlay.reactor) unawaited(widget.system?.refreshControls()); // pudo darse el permiso del brillo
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
    final target = _section(id);
    if (id != null && target == null) return;
    if (target != null && target.builder == null) {
      // una ficha que aún no abre nada (Control): solo responde al dedo
      unawaited(HapticFeedback.selectionClick());
      return;
    }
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
    showNotice(
      context,
      'Para apagar la pantalla con dos toques, activa «Kyora» en Ajustes > Accesibilidad.',
      actionLabel: 'Abrir',
      action: () => unawaited(system.openLockSettings()),
    );
  }

  void _setOverlay(_Overlay next) {
    if (_overlay == next) return;
    if (next == _Overlay.reactor) {
      unawaited(HapticFeedback.heavyImpact());
    } else if (next != _Overlay.none) {
      unawaited(HapticFeedback.lightImpact());
    }
    setState(() => _overlay = next);
  }

  /// «Atrás»: lo de encima, lo abierto en la sección, el inicio y, por último, salir (`exit: false`: en el inicio no hace nada).
  Future<void> _back({bool exit = true}) async {
    final keyboard = KyoraKeyboard.instance;
    if (keyboard.visible) {
      keyboard.close();
      return;
    }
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

  /// Lo que lleva recorrido el dedo hacia arriba o abajo sobre la barra de abajo.
  double _dockDy = 0;

  /// Deslizar sobre la barra de abajo: hacia arriba abre la lista de apps (desde donde sea) y, si ya está abierta, hacia abajo la cierra.
  void _onDockSwipeEnd(DragEndDetails details) {
    final v = details.primaryVelocity ?? 0;
    final up = _dockDy < -dockSwipeDistance || (v < -swipeVelocity && _dockDy < -24);
    final down = _dockDy > dockSwipeDistance || (v > swipeVelocity && _dockDy > 24);
    if (up && _overlay != _Overlay.apps && _overlay != _Overlay.reactor && widget.dock != null) _setOverlay(_Overlay.apps);
    if (down && _overlay == _Overlay.apps) _setOverlay(_Overlay.none);
  }

  /// En la barra de abajo basta un deslizamiento corto (no hay nada que desplazar ahí).
  static const dockSwipeDistance = 44.0;

  void _onVerticalEnd(DragEndDetails details) {
    final v = details.primaryVelocity ?? 0;
    final up = _dy < -swipeDistance || (v < -swipeVelocity && _dy < -24);
    final swipeOn = GestureScope.read(context).isOn(Gesture.homeSwipeUp);
    final down = _dy > swipeDistance || (v > swipeVelocity && _dy > 24);
    if (up && swipeOn && _overlay == _Overlay.none && widget.dock != null) _setOverlay(_Overlay.apps);
    if (down && _overlay == _Overlay.apps) _setOverlay(_Overlay.none);
  }

  @override
  Widget build(BuildContext context) {
    final section = _section(_current);
    // con el teclado abierto (escribir un prompt) se quitan las barras de la app y la sección llega hasta el teclado
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final typing = keyboard > 0;
    // una sección inmersiva esconde la barra de arriba (la de abajo se queda: es la navegación)
    final hideTop = typing || (section?.immersive == true && _overlay == _Overlay.none);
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
          child: Stack(
            fit: StackFit.expand,
            children: [
              // 2. la barra de arriba
              AnimatedPositioned(
                duration: Holo.fast,
                curve: Curves.easeOutCubic,
                left: 0,
                right: 0,
                top: hideTop ? -Holo.topBarHeight : 0,
                height: Holo.topBarHeight,
                child: ValueListenableBuilder<DateTime>(
                  valueListenable: _time,
                  builder: (context, now, _) => _TopBar(
                    section: _overlay == _Overlay.apps ? _appsSection : section,
                    now: now,
                    system: widget.system,
                    player: _current == widget.musicId ? null : widget.player,
                    notices: NoticeBell(apps: widget.dock, onTap: () => _setOverlay(_overlay == _Overlay.notices ? _Overlay.none : _Overlay.notices)),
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
                top: hideTop ? 0 : Holo.topBarHeight,
                bottom: typing ? keyboard : Holo.dockHeight,
                // lo que se va hacia los bordes desaparece en el borde de este hueco (no pasa por encima de las barras)
                child: ClipRect(
                  child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // el inicio no se destruye: escondido no se pinta ni gira
                    _Pane(
                      key: const ValueKey('home'),
                      visible: section == null,
                      intro: false,
                      child: _Home(
                        sections: widget.sections,
                        system: widget.system,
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
              ),
              // 4. lo de encima: el velo de los avisos (tocarlo cierra), la lista de apps (pantalla propia, opaca) y la lista de avisos
              IgnorePointer(
                ignoring: _overlay != _Overlay.notices,
                child: AnimatedOpacity(
                  duration: Holo.fast,
                  opacity: _overlay == _Overlay.notices ? 1 : 0,
                  child: GestureDetector(
                    key: const Key('overlay-scrim'),
                    onTap: () => _setOverlay(_Overlay.none),
                    child: ColoredBox(color: Colors.black.withValues(alpha: 0.4)),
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
                    offset: _overlay == _Overlay.apps ? Offset.zero : const Offset(0, 0.1),
                    child: AnimatedOpacity(
                      duration: Holo.medium,
                      opacity: _overlay == _Overlay.apps ? 1 : 0,
                      child: _overlay == _Overlay.apps && widget.dock != null
                          // una pantalla propia: el mismo fondo del holograma, opaco, para que no se vea la sección de debajo
                          ? ClipRect(
                              child: Stack(
                                fit: StackFit.expand,
                                clipBehavior: Clip.hardEdge,
                                children: [
                                  const ColoredBox(color: Holo.deep),
                                  // el fondo es el de toda la pantalla (se estira sobre las dos barras) para que no haya costuras
                                  const Positioned(left: 0, right: 0, top: -Holo.topBarHeight, bottom: -Holo.dockHeight, child: HoloBackground()),
                                  AppGrid(
                                    dock: widget.dock!,
                                    divisions: widget.divisions ?? _fallbackDivisions,
                                    onClose: () => _setOverlay(_Overlay.none),
                                  ),
                                ],
                              ),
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
                width: NoticePanel.width,
                child: IgnorePointer(
                  ignoring: _overlay != _Overlay.notices,
                  child: AnimatedSlide(
                    duration: Holo.medium,
                    curve: Curves.easeOutCubic,
                    offset: _overlay == _Overlay.notices ? Offset.zero : const Offset(1.1, 0),
                    child: _overlay == _Overlay.notices
                        ? NoticePanel(apps: widget.dock, onClose: () => _setOverlay(_Overlay.none))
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
                  child: Align(alignment: Alignment.bottomCenter, child: FittedBox(fit: BoxFit.scaleDown, child: AppDock(dock: widget.dock!))),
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
                    child: GestureDetector(key: const Key('corner-back'), behavior: HitTestBehavior.opaque, onTap: GestureScope.of(context).isOn(Gesture.cornerButtons) ? () => unawaited(_back(exit: false)) : null),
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
                    child: GestureDetector(key: const Key('corner-forward'), behavior: HitTestBehavior.opaque, onTap: GestureScope.of(context).isOn(Gesture.cornerButtons) ? _goForward : null),
                  ),
                ),
              ],
              // 7. toda la barra de abajo (los iconos y las esquinas): mantener el dedo un momento abre el reactor. No tapa lo de debajo: un
              //    toque sigue abriendo la app o retrocediendo.
              //    Deslizar hacia arriba sobre esa misma barra abre la lista de apps desde cualquier pantalla (hacia abajo la cierra).
              if (!typing && _overlay != _Overlay.reactor)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: cornerHeight,
                  child: RawGestureDetector(
                    key: const Key('reactor-hold'),
                    behavior: HitTestBehavior.translucent,
                    gestures: {
                      if (GestureScope.of(context).isOn(Gesture.reactorHold))
                        LongPressGestureRecognizer: GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
                          () => LongPressGestureRecognizer(duration: reactorHold),
                          (r) => r.onLongPress = () => _setOverlay(_Overlay.reactor),
                        ),
                      if (GestureScope.of(context).isOn(Gesture.dockSwipeUp) && widget.dock != null)
                        VerticalDragGestureRecognizer: GestureRecognizerFactoryWithHandlers<VerticalDragGestureRecognizer>(
                          VerticalDragGestureRecognizer.new,
                          (r) => r
                            ..onStart = ((_) => _dockDy = 0)
                            ..onUpdate = ((d) => _dockDy += d.delta.dy)
                            ..onEnd = _onDockSwipeEnd,
                        ),
                    },
                  ),
                ),
              if (_overlay == _Overlay.reactor) ...[
                Positioned.fill(
                  child: GestureDetector(
                    key: const Key('reactor-scrim'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _setOverlay(_Overlay.none),
                    child: ColoredBox(color: Colors.black.withValues(alpha: 0.55)),
                  ),
                ),
                Positioned.fill(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 6, bottom: 6, left: 16),
                    child: ReactorPanel(system: widget.system, weather: widget.weather, server: widget.server, dataUsage: widget.dataUsage, onClose: () => _setOverlay(_Overlay.none)),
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

  /// Cuánto hay que mantener el dedo en la barra de abajo para abrir el reactor (algo menos que una pulsación larga normal).
  static const reactorHold = Duration(milliseconds: 350);
  static const cornerHeight = Holo.dockHeight + 10;

  /// La «sección» que dice la barra de arriba con la lista de apps abierta.
  static final _appsSection = ShellSection(id: 'apps', label: 'Apps', glyph: HoloGlyph.apps, builder: (_) => const SizedBox.shrink());

  /// Sin controlador de divisiones (solo en pruebas): uno en memoria.
  late final AppDivisionsController _fallbackDivisions = AppDivisionsController(MemoryAppDivisionsStore());
}

/// Una pantalla del contenedor (el inicio o una sección). Al dejar de verse, sus componentes se van hacia sus bordes (`PaneMotion.exit`) y
/// después se esconde: no se pinta, no recibe toques y sus animaciones se paran. Al volver a verse (o al crearse, con [intro]) sus
/// componentes vuelven desde los bordes y sus textos se escriben otra vez.
class _Pane extends StatefulWidget {
  const _Pane({super.key, required this.visible, required this.child, this.intro = true});

  final bool visible;
  final bool intro;
  final Widget child;

  @override
  State<_Pane> createState() => _PaneState();
}

class _PaneState extends State<_Pane> with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: PaneMotion.total,
    reverseDuration: PaneMotion.exit,
    value: widget.visible && !widget.intro ? 1 : 0,
  );
  late final Animation<double> _fade = _PaneFade(_motion);
  int _run = 0;

  bool get _still => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  @override
  void initState() {
    super.initState();
    _motion.addStatusListener(_onStatus);
    if (widget.visible && widget.intro) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_still) {
          _motion.value = 1;
        } else {
          unawaited(_motion.forward());
        }
      });
    }
  }

  void _onStatus(AnimationStatus status) {
    // al acabar de irse se esconde (y al empezar a volver, se enseña)
    if (mounted && (status == AnimationStatus.dismissed || status == AnimationStatus.forward)) setState(() {});
  }

  @override
  void didUpdateWidget(covariant _Pane old) {
    super.didUpdateWidget(old);
    if (widget.visible == old.visible) return;
    if (widget.visible) {
      _run++;
      if (_still) {
        _motion.value = 1;
      } else {
        unawaited(_motion.forward(from: 0));
      }
    } else if (_still) {
      _motion.value = 0;
    } else {
      unawaited(_motion.reverse());
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gone = !widget.visible && _motion.isDismissed;
    return Offstage(
      offstage: gone,
      child: TickerMode(
        enabled: !gone,
        child: IgnorePointer(
          ignoring: !widget.visible,
          child: PaneMotion(
            animation: _motion,
            run: _run,
            child: HackExit(
              animation: _motion,
              // lo que no es un componente (un texto suelto, un fondo) se enciende y se apaga con la pantalla
              child: FadeTransition(opacity: _fade, child: RepaintBoundary(child: widget.child)),
            ),
          ),
        ),
      ),
    );
  }
}

/// Lo visible que está una pantalla entera: al irse, baja con el recorrido; al llegar, sube cuando empiezan a llegar sus componentes.
class _PaneFade extends Animation<double> with AnimationWithParentMixin<double> {
  _PaneFade(this.parent);

  @override
  final Animation<double> parent;

  @override
  double get value => parent.status == AnimationStatus.reverse ? parent.value : PaneMotion.progressOf(parent.value, 0, entering: true);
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
      pageBuilder: (context, _, _) => section.builder!(context),
    ),
  );
}

/// La barra de arriba: la marca con su trazo, la hora, la sección abierta, lo que suena y los iconos del teléfono.
class _TopBar extends StatelessWidget {
  const _TopBar({required this.section, required this.now, required this.system, required this.player, required this.onHome, required this.onMusic, this.voice, this.notices});

  final ShellSection? section;
  final DateTime now;
  final SystemController? system;

  /// Lo que suena (`null` en Music: ahí ya se ve).
  final PlayerController? player;
  final VoidCallback onHome;
  final VoidCallback onMusic;

  /// El micrófono de los comandos de voz.
  final Widget? voice;

  /// La campana de los avisos (con los iconos de las apps que tienen notificaciones).
  final Widget? notices;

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
                    HackText(section!.label.toUpperCase(), textKey: const Key('top-section'), style: Holo.label(size: 13, color: c.ink)),
                  ],
                ],
              ),
            ),
          ),
          if (player != null) ...[TopBarPlayer(player: player!, onOpen: onMusic), const SizedBox(width: 14)],
          if (notices != null) ...[notices!, const SizedBox(width: 10)],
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

/// El inicio: **las fichas de las funciones**, centradas en filas (hasta 4 por fila con 8 o menos), del mismo tamaño y lo más grandes que
/// quepan. Las que dependen de algo (Control, con la PC encendida) aparecen y desaparecen solas. Tocar dos veces el inicio fuera de las
/// fichas apaga la pantalla.
class _Home extends StatefulWidget {
  const _Home({required this.sections, required this.onOpen, required this.onDoubleTap, this.system, this.gestures});

  final List<ShellSection> sections;
  final ValueChanged<String> onOpen;
  final VoidCallback onDoubleTap;
  final SystemController? system;
  final GestureSettings? gestures;

  /// El hueco entre fichas: ancho para que no vayan pegadas.
  static const gap = 30.0;
  static const rowGap = 24.0;

  /// La medida más grande de una ficha (alto) y su proporción (ancho / alto), como las de la referencia.
  static const maxHeight = 96.0;
  static const aspect = 1.15;

  /// Cuántas fichas van por fila con [count] fichas.
  static int perRow(int count) => count <= 4 ? math.max(count, 1) : math.max(4, (count / 2).ceil());

  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  final _badges = GlobalKey();

  /// Si un punto de la pantalla cae sobre lo que tiene `key`.
  static bool _over(GlobalKey key, Offset global) {
    final box = key.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return false;
    return (Offset.zero & box.size).contains(box.globalToLocal(global));
  }

  void _onDoubleTap(Offset at) {
    if (_over(_badges, at)) return;
    unawaited(HapticFeedback.mediumImpact());
    widget.onDoubleTap();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([?widget.gestures, for (final s in widget.sections) ?s.watch]),
      builder: (context, _) {
        final sections = [for (final s in widget.sections) if (s.visible) s];
        return DoubleTapListener(
          enabled: (widget.gestures?.doubleTapOff ?? true) && widget.system != null,
          onDoubleTap: _onDoubleTap,
          child: LayoutBuilder(
            builder: (context, box) {
              final cols = _Home.perRow(sections.length);
              final rows = (sections.length / cols).ceil().clamp(1, 99);
              const pad = EdgeInsets.fromLTRB(24, 10, 24, 12);
              final byHeight = (box.maxHeight - pad.vertical - _Home.rowGap * (rows - 1)) / rows;
              final byWidth = (box.maxWidth - pad.horizontal - _Home.gap * (cols - 1)) / cols / _Home.aspect;
              final height = math.min(_Home.maxHeight, math.min(byHeight, byWidth)).clamp(60.0, _Home.maxHeight).toDouble();
              final width = height * _Home.aspect;
              return Padding(
                padding: pad,
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      key: _badges,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var r = 0; r < rows; r++) ...[
                          if (r > 0) const SizedBox(height: _Home.rowGap),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (var i = r * cols; i < math.min((r + 1) * cols, sections.length); i++) ...[
                                if (i > r * cols) const SizedBox(width: _Home.gap),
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
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

/// La barra de las 6 apps, como la de la referencia: los iconos **pegados al borde de abajo**, de pie sobre **una base de luz** (una raya
/// brillante con su resplandor) y, bajo ella, **su reflejo** apagado. Cada app lleva **un icono del paquete de Mobile** (el que se le eligió
/// o, si no, el que le va por su nombre), en blanco azulado con su halo. Tocar abre la app; mantener (en cualquier punto de la barra) abre
/// el reactor. Un lugar vacío lleva un `+`.
class AppDock extends StatelessWidget {
  const AppDock({super.key, required this.dock});

  final DockController dock;

  /// Cada lugar, casi del ancho del icono: los iconos van juntos, como en la referencia.
  static const slotWidth = 62.0;
  static const iconSize = 52.0;

  /// Lo que queda bajo la base (el reflejo): poco, así los iconos casi tocan el borde de abajo.
  static const below = 7.0;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListenableBuilder(
      listenable: dock,
      builder: (context, _) {
        final slots = dock.slots;
        final width = slotWidth * slots.length + 40;
        return SizedBox(
          key: const Key('app-dock'),
          width: width,
          height: Holo.dockHeight,
          child: CustomPaint(
            painter: _DockBasePainter(accent: c.accent, below: below),
            child: Row(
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
                      builder: (context, pressed) => Align(
                        alignment: Alignment.bottomCenter,
                        child: Opacity(
                          opacity: pressed ? 0.55 : 1,
                          child: _Reflected(
                            size: iconSize,
                            below: below,
                            child: slots[i] == null
                                ? SizedBox.square(dimension: iconSize, child: Center(child: HoloIcon(HoloGlyph.plus, size: 22, color: c.dim, glow: false)))
                                : AppIconView(package: slots[i]!.package, label: slots[i]!.label, bytes: slots[i]!.icon, size: iconSize, boxed: false, pack: true),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Un icono de pie sobre la base y, debajo, su reflejo boca abajo que se apaga hacia abajo.
class _Reflected extends StatelessWidget {
  const _Reflected({required this.size, required this.below, required this.child});

  final double size;
  final double below;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Padding(padding: const EdgeInsets.only(bottom: 1), child: child),
      SizedBox(
        height: below,
        child: ClipRect(
          child: OverflowBox(
            alignment: Alignment.topCenter,
            maxHeight: size,
            child: IgnorePointer(
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (rect) => LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.white.withValues(alpha: 0.42), Colors.white.withValues(alpha: 0)],
                  stops: [0, below / size],
                ).createShader(rect),
                child: Transform.flip(flipY: true, child: child),
              ),
            ),
          ),
        ),
      ),
    ],
  );
}

/// La base de la barra: un hilo de luz sutil a la altura de los pies de los iconos (apagándose hacia los lados) con un resplandor muy leve
/// por encima.
class _DockBasePainter extends CustomPainter {
  _DockBasePainter({required this.accent, required this.below});

  final Color accent;
  final double below;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height - below;
    final w = size.width;
    final light = Color.lerp(accent, Colors.white, 0.45)!;
    // un resplandor muy leve sobre la raya (donde se apoyan los iconos)
    canvas.drawRect(
      Rect.fromLTRB(0, y - 12, w, y),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [accent.withValues(alpha: 0), accent.withValues(alpha: 0.07)],
        ).createShader(Rect.fromLTRB(0, y - 12, w, y)),
    );
    // la raya: un hilo fino y sutil que se apaga hacia los lados
    final fade = LinearGradient(
      colors: [accent.withValues(alpha: 0), light.withValues(alpha: 0.45), light.withValues(alpha: 0.45), accent.withValues(alpha: 0)],
      stops: const [0, 0.2, 0.8, 1],
    );
    canvas.drawRect(Rect.fromLTRB(0, y - 0.4, w, y + 0.4), Paint()..shader = fade.createShader(Rect.fromLTWH(0, y, w, 1)));
  }

  @override
  bool shouldRepaint(covariant _DockBasePainter old) => old.accent != accent || old.below != below;
}
