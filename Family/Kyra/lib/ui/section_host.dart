import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/installed_apps.dart';
import '../data/nav_hint_store.dart';
import '../data/speech_input.dart';
import '../state/dock_controller.dart';
import '../theme.dart';
import '../voice/voice_assistant.dart';
import '../voice/voice_commands.dart';
import 'nav/app_sphere.dart';
import 'nav/app_list.dart';
import 'nav/function_mosaic.dart';
import 'nav/function_ring.dart';
import 'nav/voice_command.dart';
import 'widgets/app_section.dart';
import 'widgets/cut_border.dart';
import 'widgets/focus_space.dart';
import 'widgets/quick_apps.dart';
import 'widgets/radial_menu.dart';
import 'widgets/section_motion.dart';
import 'widgets/swirl_detector.dart';
import 'widgets/tile_morph.dart';

/// Las secciones de la app, **una sola a la vez**, a pantalla completa y sin barra de pestañas. Se navega con gestos de dos dedos, en
/// cualquier pantalla:
///
/// * **Pellizcar** (dos dedos que se juntan) abre las **funciones**: con CyberKyora, el **mosaico** a pantalla completa (`FunctionMosaic`:
///   las secciones, la Configuración y los atajos); si no, el anillo (`FunctionRing`).
/// * **Hacer zoom** (dos dedos que se separan) abre las **apps del teléfono**: con CyberKyora, la **lista al estilo Niagara** con el riel
///   A–Z (`AppList`); si no, la esfera (`AppSphere`).
/// * **La esquina de abajo a la derecha** (un botón invisible, `QuickAppsCorner`) abre las **8 apps rápidas** (`QuickAppsPanel`).
/// * **Mantener dos dedos quietos** abre el **comando de voz** (`VoiceCommandPanel`: «abre WhatsApp»). También al oír «Kyra».
///
/// Todo se mueve con **un solo efecto, el de Merida** (`SectionMotion`, `FlyIn`): al abrir una de las dos, el contenido se rompe con el
/// glitch de holograma y aparece lo abierto; al elegir una sección, la ficha elegida **crece** (`TileMorph`, 480 ms) hasta llenar la pantalla
/// mientras los bloques de la sección nueva se materializan uno tras otro. Tocar fuera o «atrás» lo cierran.
///
/// Al cambiar, los bloques de la sección actual se van y los de la nueva aparecen; cuando termina, la de antes **se destruye** (no queda nada
/// en segundo plano). Las páginas que se abren encima (un álbum, una tarea) también van **dentro de la pantalla**, en su propio navegador;
/// mientras hay una abierta los gestos no hacen nada y «atrás» la cierra primero.
class SectionHost extends StatefulWidget {
  const SectionHost({
    super.key,
    required this.sections,
    this.actions = const [],
    this.initial = 0,
    this.hint,
    this.canExit,
    this.dock,
    this.speech,
    this.voiceServices,
    this.voiceCommands,
    this.openSettings,
  });

  final List<AppSection> sections;

  /// Funciones que no son una sección (van detrás de las secciones): por ejemplo, abrir la Configuración.
  final List<NavAction> actions;

  /// La sección con la que se arranca (y a la que vuelve «atrás»).
  final int initial;

  /// Si ya se enseñó cómo navegar: mientras no, Inicio muestra una pista. Sin esto no hay pista.
  final NavHintStore? hint;

  /// Si «atrás» en la sección de inicio puede cerrar la app. Siendo la pantalla de inicio del teléfono no debe (se volvería a abrir sola).
  /// Sin esto, sí cierra.
  final bool Function()? canExit;

  /// Las apps del teléfono para la esfera (las elegidas y todas). Sin esto el zoom no hace nada.
  final DockController? dock;

  /// El reconocimiento de voz para los comandos de voz (y el aviso de «Kyra»). Sin esto, mantener dos dedos no hace nada.
  final SpeechInput? speech;

  /// Lo de la cuenta que puede usar el asistente de voz (la agenda, la música, el teléfono) y lo que está encendido. Sin esto, solo abre apps.
  final VoiceServices? voiceServices;
  final VoiceCommands? voiceCommands;

  /// Abre la Configuración (en una ficha) desde la voz: «abre la configuración de voz».
  final void Function(BuildContext context, String? tile)? openSettings;

  /// La clave de la pantalla del aparato (para las pruebas: ahí se hacen los gestos).
  static const screenKey = Key('device-screen');

  /// Salta a la sección con ese `id` (desde cualquier pantalla de dentro del `SectionHost`). No hace nada si no existe.
  static void goTo(BuildContext context, String id) {
    final state = context.findAncestorStateOfType<_SectionHostState>();
    state?._goToId(id);
  }

  /// Abre el comando de voz (desde cualquier pantalla de dentro del `SectionHost`).
  static void listen(BuildContext context) => context.findAncestorStateOfType<_SectionHostState>()?._listenFromAnywhere();

  /// Abre la lista de todas las apps con [query] ya escrito en el buscador (p. ej. «busca la app …» por voz).
  static void showApps(BuildContext context, {String query = ''}) => context.findAncestorStateOfType<_SectionHostState>()?._showApps(query);

  @override
  State<SectionHost> createState() => _SectionHostState();
}

/// Lo que se ve encima del fondo: nada (el contenido), el anillo de funciones o la esfera de apps.
enum _Nav { none, functions, apps, voice }

class _SectionHostState extends State<SectionHost> with TickerProviderStateMixin {
  /// El cambio de sección (`SectionMotion.total`): lo que se va y lo que llega.
  late final AnimationController _anim;

  /// El contenido que se va al abrir lo de encima (sale) y que vuelve al cerrarlo (entra): la misma línea de tiempo que el cambio de sección.
  late final AnimationController _hide;

  /// Lo abierto encima (el mosaico o la rueda): aparece tras una espera breve y se rompe al irse.
  late final AnimationController _overlay;
  late final Animation<double> _overlayShown;

  /// La ficha que crece hasta llenar la pantalla (`TileMorph`) al elegir una sección, y de dónde sale.
  late final AnimationController _morph;
  Rect? _morphFrom;

  late int _index = widget.initial;

  /// La sección que se está yendo (se destruye al terminar).
  int? _leavingIndex;

  /// Hay una sección nueva materializándose (con o sin otra yéndose).
  bool _entering = false;

  /// Lo abierto (anillo o esfera) y si se está cerrando (se deshace antes de quitarlo: ya no recibe toques).
  _Nav _nav = _Nav.none;
  bool _navClosing = false;

  /// El contenido está en medio de irse / volver ([_hideActive]), cuál de las dos ([_hideLeaving]) y si ya se fue del todo ([_contentHidden]).
  bool _hideActive = false;
  bool _hideLeaving = false;
  bool _contentHidden = false;
  int _hideRun = 0;

  /// Una acción del mosaico abrió (o va a abrir) una pantalla encima: el contenido sigue oculto hasta que esa pantalla se cierre ([_reveal]),
  /// así no reaparece un instante antes de que la tape (ronda 18: el «fondo que aparece y desaparece»).
  bool _awaitingCover = false;

  /// Las 8 apps rápidas están abiertas (flotan sobre el contenido, sin ocultarlo).
  bool _quick = false;

  /// Lo que viene escrito en el buscador de la lista de apps al abrirla.
  String _appsQuery = '';

  late bool _showHint = widget.hint != null && !widget.hint!.seen;

  /// El navegador de dentro de la pantalla y si tiene alguna página abierta encima de las secciones.
  final _navigator = GlobalKey<NavigatorState>();
  late final _observer = _CoverObserver(_onCovered);
  bool _covered = false;

  /// Las funciones del anillo de siempre: las secciones y las acciones que no son atajos.
  List<RadialEntry> get _functions => [
    for (final s in widget.sections)
      if (s.inMenu) RadialEntry(id: s.id, icon: s.icon, label: s.label, glyph: s.glyph),
    for (final a in widget.actions)
      if (!a.shortcut) RadialEntry(id: a.id, icon: a.icon, label: a.label, glyph: a.glyph),
  ];

  /// Las del mosaico de CyberKyora: las secciones (anchas), y todas las acciones, también los atajos.
  List<MosaicEntry> get _mosaic => [
    for (final s in widget.sections)
      if (s.inMenu) MosaicEntry(RadialEntry(id: s.id, icon: s.icon, label: s.label, glyph: s.glyph)),
    for (final a in widget.actions) MosaicEntry(RadialEntry(id: a.id, icon: a.icon, label: a.label, glyph: a.glyph), small: a.small),
  ];

  StreamSubscription<void>? _wakes;

  @override
  void initState() {
    super.initState();
    // al oír «Kyra», el comando de voz
    _wakes = widget.speech?.wakes.listen((_) => _listenFromAnywhere());
    _anim = AnimationController(vsync: this, duration: SectionMotion.total, value: 1)..addStatusListener(_onStatus);
    _hide = AnimationController(vsync: this, duration: SectionMotion.total, value: 1);
    _overlay = AnimationController(vsync: this, duration: SectionMotion.routeIn, reverseDuration: SectionMotion.routeOut);
    _overlayShown = CurvedAnimation(
      parent: _overlay,
      curve: Interval(SectionMotion.enterDelay.inMilliseconds / SectionMotion.routeIn.inMilliseconds, 1),
      reverseCurve: Curves.linear,
    );
    _morph = AnimationController(vsync: this, duration: SectionMotion.morph, value: 1);
  }

  @override
  void dispose() {
    unawaited(_wakes?.cancel());
    _anim.dispose();
    _hide.dispose();
    _overlay.dispose();
    _morph.dispose();
    super.dispose();
  }

  /// Con las animaciones del sistema quitadas, todo cambia de golpe.
  bool get _reduced => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && mounted && (_leavingIndex != null || _entering)) {
      setState(() {
        _leavingIndex = null;
        _entering = false;
      });
    }
  }

  void _onCovered() {
    final covered = _navigator.currentState?.canPop() ?? false;
    if (covered != _covered && mounted) setState(() => _covered = covered);
    if (!covered && _awaitingCover) _reveal();
  }

  /// La pantalla que abrió una acción del mosaico se cerró (o no llegó a abrirse): el contenido vuelve con la entrada escalonada.
  void _reveal() {
    if (!mounted || !_awaitingCover) return;
    _awaitingCover = false;
    final run = ++_hideRun;
    setState(() {
      _hideLeaving = false;
      _contentHidden = false;
      _hideActive = true;
    });
    if (_reduced) {
      _hide.value = 1;
      setState(() => _hideActive = false);
      return;
    }
    unawaited(
      _hide.forward(from: 0).then((_) {
        if (mounted && run == _hideRun && !_hideLeaving) setState(() => _hideActive = false);
      }),
    );
  }

  void _goToId(String id) {
    final index = widget.sections.indexWhere((section) => section.id == id);
    if (index >= 0) _go(index);
  }

  /// Cambia de sección con el efecto de Merida: la que estaba se rompe y se va y la nueva se materializa, bloque a bloque.
  void _go(int i) {
    if (i == _index || i < 0 || i >= widget.sections.length) return;
    FocusManager.instance.primaryFocus?.unfocus();
    // lo que hubiera abierto encima se cierra: la sección nueva se ve entera
    _navigator.currentState?.popUntil((route) => route.isFirst);
    setState(() {
      // si todavía se estaba cambiando, lo anterior se salta al final (la que se iba se destruye ya)
      _leavingIndex = _index;
      _index = i;
      _entering = true;
      _morphFrom = null;
    });
    if (_reduced) {
      _anim.value = 1;
    } else {
      unawaited(_anim.forward(from: 0));
    }
  }

  /// «Atrás»: primero lo abierto (el anillo o la esfera), después lo de dentro de la pantalla (una página abierta, o lo que la sección quiera
  /// hacer antes); después, volver a la sección de inicio; y desde ella, salir de la app.
  Future<void> _back() async {
    if (_quick) {
      setState(() => _quick = false);
      return;
    }
    if (_nav != _Nav.none) {
      unawaited(_closeNav());
      return;
    }
    final handled = await (_navigator.currentState?.maybePop() ?? Future.value(false));
    if (handled || !mounted) return;
    if (_index != widget.initial) {
      _go(widget.initial);
    } else if (widget.canExit?.call() ?? true) {
      await SystemNavigator.pop();
    }
  }

  // ---- el anillo de funciones y la esfera de apps ----

  bool get _canOpen => !_covered && _nav == _Nav.none && !_morph.isAnimating;

  /// Abre el anillo o la esfera: el contenido se rompe con el glitch y se va, y aparece lo abierto.
  void _openNav(_Nav nav, Offset at) {
    if (!_canOpen) return;
    FocusSpace.last = at;
    _awaitingCover = false;
    final run = ++_hideRun;
    setState(() {
      _nav = nav;
      _navClosing = false;
      _hideActive = true;
      _hideLeaving = true;
      _contentHidden = false;
    });
    if (_reduced) {
      _hide.value = 1;
      _overlay.value = 1;
      setState(() => _contentHidden = true);
    } else {
      unawaited(_overlay.forward(from: 0));
      unawaited(
        _hide.forward(from: 0).then((_) {
          if (mounted && run == _hideRun && _hideLeaving) setState(() => _contentHidden = true);
        }),
      );
    }
    if (_showHint) {
      setState(() => _showHint = false);
      unawaited(widget.hint?.markSeen());
    }
  }

  /// Cierra lo abierto: se rompe y, cuando acaba, vuelve el contenido con el glitch de entrada ([_finishClose]).
  Future<void> _closeNav() async {
    if (_nav == _Nav.none || _navClosing) return;
    // el comando de voz no tiene salida propia: se quita y vuelve el contenido
    if (_nav == _Nav.voice) {
      _finishClose();
      return;
    }
    setState(() => _navClosing = true);
    // el anillo y la esfera (sin estilo Cyber) tienen su propia salida: avisan con `onClosed`
    if (!cyberStyle) return;
    if (!_reduced) await _overlay.reverse();
    _finishClose();
  }

  /// Lo abierto ya se fue: se quita y el contenido vuelve (si [show]) con la entrada escalonada de Merida.
  void _finishClose({bool show = true}) {
    if (!mounted || _nav == _Nav.none) return;
    final run = ++_hideRun;
    _overlay.value = 0;
    setState(() {
      _nav = _Nav.none;
      _navClosing = false;
      _hideLeaving = false;
      _contentHidden = false;
      _hideActive = show;
    });
    if (!show) return;
    if (_reduced) {
      _hide.value = 1;
      setState(() => _hideActive = false);
      return;
    }
    unawaited(
      _hide.forward(from: 0).then((_) {
        if (mounted && run == _hideRun && !_hideLeaving) setState(() => _hideActive = false);
      }),
    );
  }

  void _pinch(Offset at) => _openNav(_Nav.functions, at);

  void _zoom(Offset at) {
    if (widget.dock == null) return;
    _appsQuery = '';
    _openNav(_Nav.apps, at);
  }

  /// La lista de apps desde donde sea (un comando de voz): se cierra lo que hubiera encima y se abre con [query] en el buscador.
  void _showApps(String query) {
    if (!mounted || widget.dock == null) return;
    if (_nav != _Nav.none) _finishClose(show: false);
    _navigator.currentState?.popUntil((route) => route.isFirst);
    _covered = false;
    _quick = false;
    _appsQuery = query;
    _openNav(_Nav.apps, MediaQuery.sizeOf(context).center(Offset.zero));
  }

  void _openQuick() {
    if (widget.dock == null || _nav != _Nav.none) return;
    if (!widget.dock!.loaded) unawaited(widget.dock!.refresh());
    setState(() => _quick = true);
  }

  void _openQuickSlot(int index) {
    setState(() => _quick = false);
    unawaited(widget.dock?.open(index));
  }

  void _pinApp(InstalledApp app) {
    final dock = widget.dock;
    if (dock == null) return;
    unawaited(showQuickSlotChooser(context, dock, app));
  }

  void _hold(Offset at) {
    if (widget.speech == null || widget.dock == null || !_commands.active) return;
    _openNav(_Nav.voice, at);
  }

  /// El comando de voz desde donde sea («Kyra»): se cierra lo que hubiera abierto encima y se abre.
  void _listenFromAnywhere() {
    if (!mounted || widget.speech == null || widget.dock == null || _morph.isAnimating || !_commands.active) return;
    if (_nav == _Nav.voice) return;
    if (_nav != _Nav.none) _finishClose(show: false);
    _navigator.currentState?.popUntil((route) => route.isFirst);
    _covered = false;
    _openNav(_Nav.voice, MediaQuery.sizeOf(context).center(Offset.zero));
  }

  /// La función de [id]: ir a la sección o hacer la acción. [tile] es el cuadro del mosaico que se tocó (en coordenadas de pantalla): la
  /// sección elegida crece desde él.
  void _runId(String id, [Rect? tile]) {
    final section = widget.sections.indexWhere((s) => s.id == id);
    final action = section >= 0 ? null : widget.actions.where((a) => a.id == id).firstOrNull;
    if (section < 0 && action == null) return;
    if (!cyberStyle) {
      // el anillo (sin estilo Cyber) tiene su propia salida: se cierra solo y, mientras, se cambia o se hace
      unawaited(_closeNav());
      if (section >= 0) {
        _go(section);
      } else {
        action!.run(_navigator.currentContext ?? context);
      }
      return;
    }
    if (section >= 0) {
      unawaited(_pickSection(section, tile));
    } else {
      unawaited(_closeAndRun(action!));
    }
  }

  /// Una acción (abrir la Configuración, un atajo): lo abierto se va y se hace; el contenido no vuelve antes, la pantalla que se abra encima
  /// lo tapa.
  Future<void> _closeAndRun(NavAction action) async {
    if (_nav == _Nav.none || _navClosing) return;
    setState(() => _navClosing = true);
    if (cyberStyle && !_reduced) await _overlay.reverse();
    if (!mounted || _nav == _Nav.none) return;
    // lo abierto se quita, pero el contenido **sigue oculto**: la pantalla que abra la acción lo tapa, y vuelve cuando esa se cierre
    _overlay.value = 0;
    _hideRun++;
    setState(() {
      _nav = _Nav.none;
      _navClosing = false;
      _awaitingCover = true;
    });
    final context = _navigator.currentContext ?? this.context;
    if (context.mounted) action.run(context);
    // si la acción no abrió nada encima (un atajo que abre un panel del sistema), el contenido vuelve ya
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _awaitingCover && !(_navigator.currentState?.canPop() ?? false)) _reveal();
    });
  }

  /// Elige una sección desde lo abierto: el mosaico se rompe y la sección nueva **crece desde la ficha** [tile] mientras sus bloques se
  /// materializan escalonados (el crecer y encoger de Merida).
  Future<void> _pickSection(int section, Rect? tile) async {
    if (_nav == _Nav.none || _navClosing) return;
    setState(() => _navClosing = true);
    if (cyberStyle && !_reduced) await _overlay.reverse();
    if (!mounted) return;
    if (section == _index) {
      _finishClose();
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    _navigator.currentState?.popUntil((route) => route.isFirst);
    _hideRun++;
    _overlay.value = 0;
    // la ficha: de pantalla a las coordenadas de este widget
    final box = context.findRenderObject();
    Rect? from;
    if (tile != null && box is RenderBox && box.hasSize) {
      final inverse = Matrix4.tryInvert(box.getTransformTo(null));
      if (inverse != null) from = MatrixUtils.transformRect(inverse, tile);
    }
    setState(() {
      _nav = _Nav.none;
      _navClosing = false;
      _hideActive = false;
      _hideLeaving = false;
      _contentHidden = false;
      // lo que había ya se fue (estaba oculto): no queda nada que se vaya
      _leavingIndex = null;
      _index = section;
      _entering = true;
      _morphFrom = _reduced ? null : from;
    });
    if (_reduced) {
      _anim.value = 1;
      _morph.value = 1;
      return;
    }
    unawaited(_anim.forward(from: 0));
    if (from != null) unawaited(_morph.forward(from: 0));
  }

  // ---- el asistente de voz ----

  late final VoiceCommands _commands = widget.voiceCommands ?? VoiceCommands.memory();

  KyraAssistant _assistant() => KyraAssistant(
    commands: _commands,
    services: widget.voiceServices ?? const VoiceServices(),
    ui: VoiceUi(
      apps: () => widget.dock?.alphabetical ?? const [],
      launch: (package) async => await widget.dock?.launch(package) ?? false,
      showApps: _showApps,
      sections: () => [
        for (final s in widget.sections) (id: s.id, label: s.label),
      ],
      openSection: _voiceSection,
      openSettings: (tile) {
        final open = widget.openSettings;
        if (open == null) return;
        _voiceCovered((context) => open(context, tile));
      },
      openUrl: (url) async {
        try {
          return await launchUrl(url, mode: LaunchMode.externalApplication);
        } catch (_) {
          return false;
        }
      },
    ),
  );

  /// La voz abre una sección: se quita el panel y se cambia (o vuelve el contenido, si ya estaba en ella).
  void _voiceSection(String id) {
    final index = widget.sections.indexWhere((s) => s.id == id);
    if (index < 0) return;
    if (_nav != _Nav.none) _finishClose(show: index == _index);
    _go(index);
  }

  /// La voz abre una pantalla encima (la Configuración): se quita el panel sin enseñar el contenido, que vuelve al cerrar esa pantalla.
  void _voiceCovered(void Function(BuildContext context) run) {
    if (_nav == _Nav.none) {
      run(_navigator.currentContext ?? context);
      return;
    }
    _overlay.value = 0;
    _hideRun++;
    setState(() {
      _nav = _Nav.none;
      _navClosing = false;
      _awaitingCover = true;
      _hideActive = true;
      _hideLeaving = true;
      _contentHidden = true;
    });
    final ctx = _navigator.currentContext ?? context;
    if (ctx.mounted) run(ctx);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _awaitingCover && !(_navigator.currentState?.canPop() ?? false)) _reveal();
    });
  }

  void _pickApp(InstalledApp app) {
    unawaited(widget.dock?.launch(app.package));
    unawaited(_closeNav());
  }

  Widget _layer(int i, {required bool leaving}) {
    final moving = _leavingIndex != null || _entering;
    // mientras el contenido se va o vuelve (al abrir o cerrar lo de encima), manda esa línea de tiempo en lugar de la del cambio de sección
    final hiding = _hideActive;
    // siempre la misma estructura: la sección conserva su estado al pasar de «la que llega» a «la que se va»
    return KeyedSubtree(
      key: ValueKey(widget.sections[i].id),
      // la que se va no recibe toques; la que llega sí, desde el primer momento
      child: IgnorePointer(
        ignoring: moving && leaving,
        child: SectionMotion(
          animation: hiding ? _hide : _anim,
          leaving: hiding ? _hideLeaving : leaving,
          moving: hiding || moving,
          // cada sección con su `ScaffoldMessenger`, para que sus avisos salgan solo en su pantalla
          child: ScaffoldMessenger(child: Builder(builder: widget.sections[i].builder)),
        ),
      ),
    );
  }

  /// Lo visible que está todo el contenido (lo que no son bloques también se va y vuelve con ellos): se apaga en lo que tarda un bloque en irse
  /// y vuelve en cuanto empieza a aparecer.
  double _contentOpacity() {
    if (!_hideActive) return 1;
    final t = _hide.value;
    if (_hideLeaving) return 1 - SectionMotion.exitProgress(t);
    return Curves.easeOut.transform((t * SectionMotion.total.inMilliseconds / SectionMotion.enterTime.inMilliseconds).clamp(0.0, 1.0));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final sections = Stack(
      fit: StackFit.expand,
      children: [
        // la que se va (debajo) y la que llega (encima)
        if (_leavingIndex != null) _layer(_leavingIndex!, leaving: true),
        _layer(_index, leaving: false),
      ],
    );
    final dock = widget.dock;
    return PopScope(
      // «atrás» lo decide `_back`: la app solo se cierra desde la sección de inicio y sin nada abierto encima
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_back());
      },
      // el anillo, la esfera y la pista van fuera de los `Scaffold`: sin este `Material` su texto no heredaría la letra del tema
      child: Material(
        type: MaterialType.transparency,
        child: DefaultTextStyle.merge(
          style: TextStyle(fontFamily: bodyFont, color: c.ink),
          child: KeyedSubtree(
            key: SectionHost.screenKey,
            child: NavGestureDetector(
              enabled: _canOpen,
              onPinch: _pinch,
              onZoom: _zoom,
              onHold: widget.speech == null ? null : _hold,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // el contenido: con lo de encima abierto se rompe y se va (sigue vivo, solo no se ve); al elegir una sección, crece desde su ficha
                  IgnorePointer(
                    ignoring: _nav != _Nav.none,
                    child: TileMorph(
                      animation: _morph,
                      from: _morphFrom,
                      child: Navigator(
                        key: _navigator,
                        observers: [_observer],
                        // se oculta la página de las secciones (no el navegador): lo que una acción abra encima se ve aunque el contenido siga oculto
                        pages: [
                          MaterialPage<void>(
                            key: const ValueKey('sections'),
                            child: AnimatedBuilder(
                              animation: _hide,
                              child: sections,
                              builder: (context, body) => Offstage(
                                offstage: _contentHidden,
                                child: Opacity(opacity: _contentOpacity(), child: body),
                              ),
                            ),
                          ),
                        ],
                        onDidRemovePage: (_) {},
                      ),
                    ),
                  ),
                  if (_showHint && _index == widget.initial && !_covered && _nav == _Nav.none)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: MediaQuery.paddingOf(context).bottom + 20,
                      child: IgnorePointer(child: Center(child: NavHintPill(ink: c.ink))),
                    ),
                  if (_nav == _Nav.functions)
                    Positioned.fill(
                      child: IgnorePointer(
                        ignoring: _navClosing,
                        child: cyberStyle
                            // sus cuadros del fondo se encienden y se apagan con el mosaico (`direct`), no de golpe
                            ? SectionMotion(
                                animation: _overlayShown,
                                leaving: false,
                                moving: false,
                                direct: true,
                                child: HologramReveal(
                                  animation: _overlayShown,
                                  edge: MotionEdge.top,
                                  child: FunctionMosaic(entries: _mosaic, currentId: widget.sections[_index].id, onPick: _runId, onClose: () => unawaited(_closeNav())),
                                ),
                              )
                            : FunctionRing(
                                entries: _functions,
                                currentId: widget.sections[_index].id,
                                onPick: (i) => _runId(_functions[i].id),
                                onClose: () => unawaited(_closeNav()),
                                closing: _navClosing,
                                onClosed: _finishClose,
                              ),
                      ),
                    ),
                  if (_nav == _Nav.apps && dock != null)
                    Positioned.fill(
                      child: IgnorePointer(
                        ignoring: _navClosing,
                        child: ListenableBuilder(
                          listenable: dock,
                          builder: (context, _) => cyberStyle
                              ? HologramReveal(
                                  animation: _overlayShown,
                                  edge: MotionEdge.right,
                                  child: AppList(apps: dock.alphabetical, initialQuery: _appsQuery, onOpen: _pickApp, onPin: _pinApp, onClose: () => unawaited(_closeNav())),
                                )
                              : AppSphere(
                                  groups: appGroups(dock.slots, dock.alphabetical),
                                  onOpen: _pickApp,
                                  onClose: () => unawaited(_closeNav()),
                                  closing: _navClosing,
                                  onClosed: _finishClose,
                                ),
                        ),
                      ),
                    ),
                  // el botón invisible de las apps rápidas: en Inicio, sin nada abierto encima y sin el teclado (en otras secciones la esquina es
                  // de su propio contenido, p. ej. el botón de enviar del chat)
                  if (cyberStyle && dock != null && _index == widget.initial && _nav == _Nav.none && !_covered && !_quick && MediaQuery.viewInsetsOf(context).bottom == 0)
                    Positioned(right: 0, bottom: 0, child: QuickAppsCorner(onOpen: _openQuick)),
                  if (_quick && dock != null)
                    Positioned.fill(
                      child: QuickAppsPanel(
                        dock: dock,
                        onOpen: _openQuickSlot,
                        onEmpty: (i) {
                          setState(() => _quick = false);
                          unawaited(showQuickAppPicker(context, dock, i));
                        },
                        onClose: () => setState(() => _quick = false),
                      ),
                    ),
                  if (_nav == _Nav.voice && widget.speech != null && dock != null)
                    Positioned.fill(
                      child: VoiceCommandPanel(
                        speech: widget.speech!,
                        assistant: _assistant(),
                        speak: _commands.spoken,
                        // solo si sigue abierto el panel de voz (lo que pidió pudo abrir ya otra cosa, como la lista de apps)
                        onClose: () {
                          if (_nav == _Nav.voice) unawaited(_closeNav());
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// La pista de cómo se navega: una píldora oscura con el texto.
class NavHintPill extends StatelessWidget {
  const NavHintPill({super.key, required this.ink});

  static const text = 'pellizca para ver las funciones · gira el dedo para ver las apps';

  final Color ink;

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('nav-hint'),
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    decoration: ShapeDecoration(
      color: context.colors.plate,
      shape: CutBorder(side: BorderSide(color: context.colors.edge)),
    ),
    child: Text(text, textAlign: TextAlign.center, style: lcdStatus(color: ink)),
  );
}

/// Avisa cuando se abre o se cierra una página encima de las secciones.
class _CoverObserver extends NavigatorObserver {
  _CoverObserver(this.onChange);

  final VoidCallback onChange;

  void _later() => WidgetsBinding.instance.addPostFrameCallback((_) => onChange());

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _later();

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _later();

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => _later();

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) => _later();
}
