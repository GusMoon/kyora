import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../theme.dart' show cyberStyle;

/// Por qué borde de la pantalla sale y entra un bloque.
enum MotionEdge { top, bottom, left, right }

/// El cambio de sección que está en marcha, para los bloques (`FlyIn`) de una sección. Es un efecto de **cristal inteligente + holograma**
/// (la ventana de Tony Stark en *Iron Man*, ronda 19) con **dispersión** (ronda 20): primero los bloques de la sección que se va se apagan y se
/// alejan, todos a la vez, cada uno en una dirección distinta; después los de la que llega vienen desde otras direcciones y se proyectan uno
/// tras otro (escalonados): una línea fina del acento baja revelándolos y un destello de espejo los cruza una vez. **Nunca chocan**: todos se
/// mueven con la misma homotecia respecto a un punto al azar (ver [scatterOf]), que solo aumenta la distancia entre dos bloques.
/// Sin saltos, parpadeo ni franjas.
class SectionMotion extends InheritedWidget {
  const SectionMotion({super.key, required this.animation, required this.leaving, required this.moving, this.direct = false, this.seed = 0, required super.child});

  /// El número de este cambio: de él salen el punto y la escala de la dispersión, así cada cambio se ve distinto (y los dos lados de uno, igual).
  final int seed;

  /// Lo que se ve es directamente el valor de [animation] (0 oculto → 1 entero), sin las esperas ni el escalonado de un cambio de sección. Lo
  /// usan los paneles que se abren encima (el mosaico de funciones, la lista de apps): así sus cuadros del fondo se encienden y se apagan
  /// con el panel, no de golpe.
  final bool direct;

  /// El avance del cambio, de 0 a 1 y sin curva: cada bloque le aplica su propio tiempo. Lo dura `total`.
  final Animation<double> animation;

  /// Esta sección es la que se va.
  final bool leaving;

  /// Hay un cambio en curso.
  final bool moving;

  /// Lo que tarda un bloque en irse y en aparecer, la espera entre que empieza la salida y empieza la entrada, y la separación entre un
  /// bloque y el siguiente de la misma sección.
  static const exitTime = Duration(milliseconds: 90);
  static const enterTime = Duration(milliseconds: 150);
  static const enterDelay = Duration(milliseconds: 60);
  static const step = Duration(milliseconds: 15);

  /// El `order` más alto que se tiene en cuenta.
  static const maxOrder = 5;

  /// Lo que dura el cambio entero.
  static const total = Duration(milliseconds: 285);

  /// Lo que se desplaza un bloque (px) desde su borde en las pantallas empujadas y los paneles (no en los bloques de una sección, que se
  /// dispersan), y los pasos del temblor leve de lo que se apaga.
  static const drift = 6.0;
  static const ticks = 9;

  static double _phase(double t, Duration start, Duration length) =>
      ((t * total.inMilliseconds - start.inMilliseconds) / length.inMilliseconds).clamp(0.0, 1.0);

  /// Lo que lleva recorrido de su salida un bloque: 0 en su sitio, 1 ido. Salen todos a la vez (`order` no cuenta).
  static double exitProgress(double t, [int order = 0]) => _phase(t, Duration.zero, exitTime);

  /// Lo que lleva recorrido de su aparición un bloque: 0 oculto, 1 en su sitio.
  static double enterProgress(double t, int order) => Curves.easeOut.transform(_phase(t, enterDelay + step * order.clamp(0, maxOrder), enterTime));

  /// La espera (en milisegundos) que le queda a un bloque de turno `order` para empezar a aparecer, estando el cambio en `t`; 0 si ya empezó.
  static double waitFor(double t, int order) => math.max(0.0, (enterDelay + step * order.clamp(0, maxOrder)).inMilliseconds - t * total.inMilliseconds);

  /// Un número «al azar» entre 0 y 1, siempre el mismo para la misma semilla y el mismo paso (así el glitch salta a saltos, no a cada cuadro).
  static double noise(int seed, int tick) {
    var x = (seed * 374761393 + tick * 668265263) & 0x7fffffff;
    x = ((x ^ (x >> 13)) * 1274126177) & 0x7fffffff;
    return (x & 0xffff) / 0xffff;
  }

  /// Lo visible que está un bloque con el avance `shown` (0 oculto → 1 entero): sube de forma continua, sin parpadeo.
  static double glitchOpacity(double shown, int seed) => Curves.easeOut.transform(shown.clamp(0.0, 1.0));

  /// Lo visible que está algo que **se apaga** (un panel que se cierra) con el avance `shown` (1 entero → 0 ido): baja de forma continua, sin
  /// parpadeo. Es la versión sutil del glitch para las salidas: rápida y limpia.
  static double quietOpacity(double shown) => Curves.easeIn.transform(shown.clamp(0.0, 1.0));

  /// Dónde está algo que se apaga: un temblor leve de lado a lado (3 px como mucho) que se acaba al quedar entero.
  static Offset quietShift(double shown, int seed) {
    if (shown >= 1) return Offset.zero;
    final g = 1 - shown.clamp(0.0, 1.0);
    return Offset((noise(seed, (shown * 6).floor()) - 0.5) * 6 * g, 0);
  }

  /// Dónde está un bloque con el avance `shown`: viene un poco desde su borde (sin saltos de lado).
  static Offset glitchShift(double shown, int seed, MotionEdge edge) {
    if (shown >= 1) return Offset.zero;
    return FlyIn.driftFor(edge) * (1 - shown.clamp(0.0, 1.0));
  }

  /// El crecer/encoger de la ficha de una sección (el *View Transition* de Merida): lo que dura y su curva `cubic-bezier(0.2, 0.8, 0.2, 1)`.
  static const morph = Duration(milliseconds: 200);
  static const morphCurve = Cubic(0.2, 0.8, 0.2, 1);

  /// Lo que dura una pantalla empujada al abrirse (la espera y la aparición) y al cerrarse (la salida).
  static const routeIn = Duration(milliseconds: 160);
  static const routeOut = exitTime;

  /// La **dispersión** de los bloques de una sección en el cambio [motion], para una pantalla de [screen]: el punto P (en coordenadas de
  /// pantalla) y cuánto se alejan de él en cada eje (`amount`: cada bloque se desplaza `(centro − P) · amount`). Es una homotecia común a todos
  /// los bloques con escala `≥ 1`, así que **la distancia entre dos bloques solo crece y nunca se solapan**, vayan adonde vayan. Al irse la
  /// escala sube de 1 a `kx`/`ky` (1,5 a 2,4); al llegar, con otro punto, baja de ahí a 1. Sin cambio, en un panel (`direct`) o con la
  /// sección quieta, no hay dispersión (`null`).
  static ({Offset point, Offset amount})? scatterOf(SectionMotion? motion, Size screen) {
    if (motion == null || motion.direct || screen.isEmpty) return null;
    final t = motion.animation.value;
    final double a;
    if (motion.leaving) {
      a = Curves.easeIn.transform(exitProgress(t));
    } else {
      final span = (total - enterDelay).inMilliseconds;
      a = 1 - Curves.easeOut.transform(((t * total.inMilliseconds - enterDelay.inMilliseconds) / span).clamp(0.0, 1.0));
    }
    if (a <= 0) return null;
    final salt = motion.leaving ? 1 : 2;
    final seed = motion.seed;
    final point = Offset((0.2 + 0.6 * noise(seed * 7 + salt, 1)) * screen.width, (0.2 + 0.6 * noise(seed * 7 + salt, 2)) * screen.height);
    final kx = 1.5 + 0.9 * noise(seed * 7 + salt, 3);
    final ky = 1.5 + 0.9 * noise(seed * 7 + salt, 4);
    return (point: point, amount: Offset((kx - 1) * a, (ky - 1) * a));
  }

  /// Lo visible que está un bloque de turno [order] (0 oculto → 1 en su sitio) en el cambio [motion]; sin cambio, 1.
  static double shownOf(SectionMotion? motion, int order) {
    if (motion == null) return 1;
    final t = motion.animation.value;
    if (motion.direct) return t.clamp(0.0, 1.0);
    return motion.leaving ? 1 - exitProgress(t, order) : enterProgress(t, order);
  }

  static SectionMotion? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<SectionMotion>();

  /// ¿Hay un cambio de sección en curso? Fuera de una sección, nunca.
  static bool movingOf(BuildContext context) => maybeOf(context)?.moving ?? false;

  @override
  bool updateShouldNotify(SectionMotion oldWidget) =>
      oldWidget.animation != animation || oldWidget.leaving != leaving || oldWidget.moving != moving || oldWidget.direct != direct || oldWidget.seed != seed;
}

/// Un bloque de una sección (un título, una tarjeta, una lista, una barra…): en la sección nueva **se proyecta** en su turno (`order`) como
/// por un cristal inteligente —una línea fina del acento baja revelándolo y un destello de espejo lo cruza una vez— hasta quedar nítido; al
/// cambiar de sección se apaga igual y desaparece en un instante. Se pinta una vez en su propia capa. Fuera de una sección (pantallas
/// empujadas, pruebas sueltas) se queda quieto.
class FlyIn extends StatelessWidget {
  const FlyIn({super.key, required this.edge, this.order = 0, required this.child});

  /// El borde desde el que llega (un poco) y hacia el que se va.
  final MotionEdge edge;

  /// Su turno dentro de la sección (de 0 a `maxOrder`): cada turno empieza un poco después del anterior.
  final int order;

  final Widget child;

  /// De dónde viene el bloque al aparecer (y adonde se va), por su borde.
  static Offset driftFor(MotionEdge edge) => switch (edge) {
    MotionEdge.top => const Offset(0, -SectionMotion.drift),
    MotionEdge.bottom => const Offset(0, SectionMotion.drift),
    MotionEdge.left => const Offset(-SectionMotion.drift, 0),
    MotionEdge.right => const Offset(SectionMotion.drift, 0),
  };

  @override
  Widget build(BuildContext context) {
    final motion = SectionMotion.maybeOf(context);
    final accent = Theme.of(context).colorScheme.primary;
    final screen = MediaQuery.maybeSizeOf(context) ?? Size.zero;
    // siempre la misma estructura, también sin sección alrededor: si cambiara a mitad, el bloque perdería su estado
    return AnimatedBuilder(
      animation: motion?.animation ?? kAlwaysCompleteAnimation,
      child: RepaintBoundary(child: _InsideFlyIn(child: child)),
      builder: (context, body) {
        final shown = SectionMotion.shownOf(motion, order); // 0 oculto, 1 en su sitio
        // en un panel (`direct`) no hay dispersión: solo el empujoncito de siempre
        final scatter = SectionMotion.scatterOf(motion, screen);
        final panel = motion != null && motion.direct;
        return Transform.translate(
          offset: panel ? SectionMotion.glitchShift(shown, 0, edge) : Offset.zero,
          child: GlassReveal(shown: shown, accent: accent, scatterPoint: scatter?.point, scatterAmount: scatter?.amount ?? Offset.zero, child: body),
        );
      },
    );
  }
}

/// Marca lo que ya va dentro de un bloque (`FlyIn`), para que un bloque automático (`AutoFlyIn`) no se mueva dos veces.
class _InsideFlyIn extends InheritedWidget {
  const _InsideFlyIn({required super.child});

  @override
  bool updateShouldNotify(_InsideFlyIn old) => false;
}

/// Un bloque **automático** para piezas que se repiten en muchas pantallas (una fila de datos…): con el estilo CyberKyora es un `FlyIn`
/// salvo que ya esté dentro de otro (entonces se mueve con él); sin el estilo, nada.
class AutoFlyIn extends StatelessWidget {
  const AutoFlyIn({super.key, this.edge = MotionEdge.left, this.order = 2, required this.child});

  final MotionEdge edge;
  final int order;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!cyberStyle || context.getInheritedWidgetOfExactType<_InsideFlyIn>() != null) return child;
    return FlyIn(edge: edge, order: order, child: child);
  }
}

/// Cambia entre las **pestañas** de una pantalla (Nube…) con el efecto de Merida: los bloques de la que se ve se van uno por uno y
/// después llegan los de la nueva, igual que al cambiar de sección. [builder] recibe la pestaña que hay que **enseñar** (la nueva solo cuando la
/// anterior ya se fue), y puede usar un `IndexedStack` para conservar el estado. En reposo deja pasar el cambio de sección de alrededor.
class CyberSwitch extends StatefulWidget {
  const CyberSwitch({super.key, required this.index, required this.builder});

  final int index;
  final Widget Function(BuildContext context, int shown) builder;

  @override
  State<CyberSwitch> createState() => _CyberSwitchState();
}

class _CyberSwitchState extends State<CyberSwitch> with TickerProviderStateMixin {
  late int _shown = widget.index;
  late final AnimationController _out = AnimationController(vsync: this, duration: SectionMotion.exitTime);
  late final AnimationController _in = AnimationController(vsync: this, duration: SectionMotion.total);
  late final Animation<double> _outTime = _out.drive(Tween(begin: 0.0, end: SectionMotion.exitTime.inMilliseconds / SectionMotion.total.inMilliseconds));
  Animation<double>? _motion;
  bool _leaving = false;
  int _run = 0;

  @override
  void didUpdateWidget(CyberSwitch old) {
    super.didUpdateWidget(old);
    if (widget.index == old.index) return;
    // (ya se va a construir: no hace falta `setState`)
    _leaving = true;
    _motion = _outTime;
    unawaited(_go(widget.index, ++_run));
  }

  Future<void> _go(int to, int run) async {
    await _out.forward(from: 0);
    if (!mounted || run != _run) return;
    setState(() {
      _shown = to;
      _leaving = false;
      _motion = _in;
    });
    await _in.forward(from: 0);
    if (!mounted || run != _run) return;
    setState(() => _motion = null);
  }

  @override
  void dispose() {
    _out.dispose();
    _in.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final outer = SectionMotion.maybeOf(context);
    final motion = _motion;
    // siempre un `SectionMotion` (aunque en reposo repita el de fuera), para que nada pierda su estado al empezar o acabar
    return SectionMotion(
      animation: motion ?? outer?.animation ?? kAlwaysCompleteAnimation,
      leaving: motion != null ? _leaving : (outer?.leaving ?? false),
      moving: motion != null || (outer?.moving ?? false),
      child: IgnorePointer(ignoring: motion != null, child: widget.builder(context, _shown)),
    );
  }
}

/// El efecto de cristal + holograma de un cambio **dentro de una pantalla** (de una vista a otra, o al abrir una pantalla empujada): lo de
/// dentro se proyecta bajo una línea del acento con un destello de espejo según el avance de [animation] (0 oculto → 1 nítido), y al revés al
/// irse. Es el mismo efecto que el de los bloques de una sección (`FlyIn`), pero movido por la animación que se le da. Se pinta una vez en su
/// propia capa; con la animación completa no hace nada.
class HologramReveal extends StatelessWidget {
  const HologramReveal({super.key, required this.animation, this.edge = MotionEdge.bottom, this.seed = 3, required this.child});

  final Animation<double> animation;
  final MotionEdge edge;
  final int seed;
  final Widget child;

  /// [body] con el efecto que le toca a `shown` (0 oculto → 1 nítido): se proyecta bajo una línea y lo cruza un destello.
  static Widget glass({required double shown, required MotionEdge edge, required Color accent, required Widget body}) {
    final s = shown.clamp(0.0, 1.0);
    return Transform.translate(offset: SectionMotion.glitchShift(s, 0, edge), child: GlassReveal(shown: s, accent: accent, child: body));
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return AnimatedBuilder(
      animation: animation,
      child: RepaintBoundary(child: child),
      builder: (context, body) => glass(shown: Curves.easeOut.transform(animation.value.clamp(0.0, 1.0)), edge: edge, accent: accent, body: body!),
    );
  }
}

/// Lo mismo que [HologramReveal] pero **solo al aparecer**: lo que se monta por primera vez (un panel que se abre dentro de una pantalla) se
/// materializa una vez en [duration] y se queda nítido.
class HologramIn extends StatelessWidget {
  const HologramIn({super.key, this.duration = SectionMotion.enterTime, this.edge = MotionEdge.top, this.seed = 17, required this.child});

  final Duration duration;
  final MotionEdge edge;
  final int seed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: duration,
      curve: Curves.easeOut,
      child: RepaintBoundary(child: child),
      builder: (context, shown, body) => HologramReveal.glass(shown: shown, edge: edge, accent: accent, body: body!),
    );
  }
}

/// Una pantalla empujada (Configuración, un álbum, una carpeta…) con **la** transición de la app, la de Merida: la que estaba se rompe y se
/// va en un instante ([SectionMotion.routeOut]) y la nueva se materializa con el glitch de holograma tras una espera breve; al cerrarla, igual
/// a la inversa.
Route<T> mobileRoute<T>(WidgetBuilder builder, {RouteSettings? settings}) => PageRouteBuilder<T>(
  settings: settings,
  transitionDuration: SectionMotion.routeIn,
  reverseTransitionDuration: SectionMotion.routeOut,
  pageBuilder: (context, _, _) => builder(context),
  transitionsBuilder: (context, animation, secondary, child) => mobileTransition(animation, secondary, child),
);

/// El cuerpo de [mobileRoute]: el holograma movido por la animación de la ruta ([animation]: al abrirse, con la espera de
/// [SectionMotion.enterDelay]) y, si otra pantalla se pone encima o se quita ([secondary]), el mismo glitch al irse y al volver.
Widget mobileTransition(Animation<double> animation, Animation<double> secondary, Widget child) {
  final wait = SectionMotion.enterDelay.inMilliseconds / SectionMotion.routeIn.inMilliseconds;
  // lo que tarda en irse (al taparla), en la línea de tiempo de la que se pone encima
  final span = SectionMotion.routeOut.inMilliseconds / SectionMotion.routeIn.inMilliseconds;
  return AnimatedBuilder(
    animation: Listenable.merge([animation, secondary]),
    child: RepaintBoundary(child: child),
    builder: (context, body) {
      final accent = Theme.of(context).colorScheme.primary;
      final covered = secondary.value > 0 || secondary.status == AnimationStatus.forward;
      final double shown;
      if (covered) {
        final sec = secondary.value;
        shown = secondary.status == AnimationStatus.reverse ? 1 - sec : 1 - (sec / span).clamp(0.0, 1.0);
      } else {
        final raw = animation.status == AnimationStatus.reverse ? animation.value : ((animation.value - wait) / (1 - wait)).clamp(0.0, 1.0);
        shown = Curves.easeOut.transform(raw);
      }
      return IgnorePointer(
        ignoring: covered && shown < 1,
        child: HologramReveal.glass(shown: shown, edge: MotionEdge.bottom, accent: accent, body: body!),
      );
    },
  );
}

/// El efecto de **cristal inteligente + holograma** sobre [child] según [shown] (0 oculto → 1 nítido): lo de dentro se **proyecta de arriba
/// abajo** bajo una línea fina del [accent] (nítido por encima, con un fundido suave por debajo y cada vez más opaco) y un **destello
/// diagonal de espejo** lo cruza una vez. Sin saltos, parpadeo ni franjas. Con `shown` ≥ 1 no hace nada (ni capa propia).
///
/// Con [scatterPoint] y [scatterAmount] (la dispersión de `SectionMotion.scatterOf`) el bloque se pinta **desplazado**
/// `(centro en reposo − scatterPoint) · scatterAmount`; los toques y las medidas lo siguen.
class GlassReveal extends SingleChildRenderObjectWidget {
  const GlassReveal({super.key, required this.shown, required this.accent, this.scatterPoint, this.scatterAmount = Offset.zero, super.child});

  final double shown;
  final Color accent;
  final Offset? scatterPoint;
  final Offset scatterAmount;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderGlass(shown, accent, scatterPoint, scatterAmount);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderGlass)
      ..shown = shown
      ..accent = accent
      ..scatterPoint = scatterPoint
      ..scatterAmount = scatterAmount;
  }
}

class _RenderGlass extends RenderProxyBox {
  _RenderGlass(this._shown, this._accent, this._scatterPoint, this._scatterAmount);

  /// Lo que se desplazó en el último pintado (los toques y las medidas lo siguen).
  Offset _shift = Offset.zero;

  Offset? _scatterPoint;
  set scatterPoint(Offset? value) {
    if (value == _scatterPoint) return;
    _scatterPoint = value;
    markNeedsPaint();
  }

  Offset _scatterAmount;
  set scatterAmount(Offset value) {
    if (value == _scatterAmount) return;
    _scatterAmount = value;
    markNeedsPaint();
  }

  double _shown;
  set shown(double value) {
    if (value == _shown) return;
    _shown = value;
    markNeedsPaint();
  }

  Color _accent;
  set accent(Color value) {
    if (value == _accent) return;
    _accent = value;
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => child != null;

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      result.addWithPaintOffset(offset: _shift, position: position, hitTest: (result, transformed) => child?.hitTest(result, position: transformed) ?? false);

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {
    transform.multiply(Matrix4.translationValues(_shift.dx, _shift.dy, 0));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    final point = _scatterPoint;
    if (point != null && (_scatterAmount.dx != 0 || _scatterAmount.dy != 0)) {
      // el centro en reposo (esta caja no cuenta su propio desplazamiento al medirlo)
      final c = localToGlobal(size.center(Offset.zero));
      _shift = Offset((c.dx - point.dx) * _scatterAmount.dx, (c.dy - point.dy) * _scatterAmount.dy);
    } else {
      _shift = Offset.zero;
    }
    if (_shown >= 1) {
      layer = null;
      context.paintChild(child, offset + _shift);
      return;
    }
    if (_shown <= 0) {
      layer = null;
      return;
    }
    offset += _shift;
    final rect = offset & size;
    final mask = GlassPainter.mask(_shown);
    final shaderLayer = (layer is ShaderMaskLayer ? layer! as ShaderMaskLayer : ShaderMaskLayer())
      ..shader = ui.Gradient.linear(rect.topCenter, rect.bottomCenter, mask.colors, mask.stops)
      ..maskRect = rect
      ..blendMode = BlendMode.dstIn;
    layer = shaderLayer;
    context.pushLayer(shaderLayer, super.paint, offset);
    GlassPainter.paintOver(context.canvas, rect, _shown, _accent);
  }
}

/// El dibujo del [GlassReveal]: la máscara que proyecta lo de dentro y, encima, la línea del acento y el destello de espejo.
abstract final class GlassPainter {
  /// Lo difuso que es el fundido bajo la línea (la fracción del alto).
  static const soft = 0.22;

  /// Los colores y paradas de la máscara de `shown`: opaco (según lo avanzado) por encima de la línea y transparente por debajo.
  static ({List<Color> colors, List<double> stops}) mask(double shown) {
    final s = shown.clamp(0.0, 1.0);
    final alpha = Curves.easeOut.transform(math.min(1.0, s * 1.5));
    final end = (s * (1 + soft)).clamp(0.0, 1.0);
    final start = (s * (1 + soft) - soft).clamp(0.0, 1.0);
    return (
      colors: [Colors.white.withValues(alpha: alpha), Colors.white.withValues(alpha: alpha), Colors.white.withValues(alpha: 0)],
      stops: [0.0, start, end <= start ? math.min(1.0, start + 0.001) : end],
    );
  }

  /// Pinta sobre [r] la línea del acento (en el borde de lo proyectado) y el destello de espejo, para el avance [shown].
  static void paintOver(Canvas canvas, Rect r, double shown, Color accent) {
    final s = shown.clamp(0.0, 1.0);
    if (s <= 0 || s >= 1 || r.isEmpty) return;
    canvas.save();
    canvas.clipRect(r);
    // el destello: una franja diagonal clara que cruza de izquierda a derecha una sola vez (se enciende y se apaga con el avance)
    final glint = math.sin(math.pi * s);
    final w = r.width * 0.34;
    final cx = r.left + (s * 1.5 - 0.25) * r.width;
    final skew = math.min(r.height * 0.25, 40.0);
    final band = Path()
      ..moveTo(cx - w / 2 + skew, r.top)
      ..lineTo(cx + w / 2 + skew, r.top)
      ..lineTo(cx + w / 2 - skew, r.bottom)
      ..lineTo(cx - w / 2 - skew, r.bottom)
      ..close();
    canvas.drawPath(
      band,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(cx - w / 2, 0),
          Offset(cx + w / 2, 0),
          [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: 0.16 * glint), Colors.white.withValues(alpha: 0)],
          const [0, 0.5, 1],
        ),
    );
    // la línea de proyección: un hilo del acento con un leve resplandor por encima
    final y = r.top + r.height * (s * (1 + soft) - soft * 0.5).clamp(0.0, 1.0);
    final fade = 1 - s;
    canvas.drawRect(
      Rect.fromLTRB(r.left, y - 6, r.right, y),
      Paint()..shader = ui.Gradient.linear(Offset(0, y - 6), Offset(0, y), [accent.withValues(alpha: 0), accent.withValues(alpha: 0.18 * fade)]),
    );
    canvas.drawRect(Rect.fromLTRB(r.left, y - 0.5, r.right, y + 0.5), Paint()..color = accent.withValues(alpha: 0.85 * fade));
    canvas.restore();
  }
}

/// Un `FlyIn` para la barra de arriba de un `Scaffold`: aparece y se va por el borde de arriba.
class FlyInBar extends StatelessWidget implements PreferredSizeWidget {
  const FlyInBar({super.key, required this.child});

  final PreferredSizeWidget child;

  @override
  Size get preferredSize => child.preferredSize;

  @override
  Widget build(BuildContext context) => FlyIn(edge: MotionEdge.top, child: child);
}
